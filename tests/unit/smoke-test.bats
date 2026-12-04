#!/usr/bin/env bats
# Unit tests for smoke-test.sh

SCRIPT="$BATS_TEST_DIRNAME/../../skills/smoke-testing/scripts/smoke-test.sh"

@test "smoke-test.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "smoke-test.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "smoke-test.sh fails with no args" {
  run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}

@test "smoke-test.sh fails without --function-app-name" {
  run bash "$SCRIPT" --resource-group myRG --environment dev --key-vault-name myKV
  [ "$status" -ne 0 ]
  [[ "$output" == *"function-app-name"* ]]
}

@test "smoke-test.sh fails without --key-vault-name" {
  run bash "$SCRIPT" --resource-group myRG --environment dev --function-app-name myFA
  [ "$status" -ne 0 ]
  [[ "$output" == *"key-vault-name"* ]]
}

@test "smoke-test.sh rejects unknown flags" {
  run bash "$SCRIPT" --nonsense true
  [ "$status" -ne 0 ]
}

@test "smoke-test.sh checks Key Vault in source" {
  grep -qi "keyvault\|key-vault\|KeyVault" "$SCRIPT"
}

@test "smoke-test.sh checks HTTP health in source" {
  grep -qi "http\|health\|curl" "$SCRIPT"
}

# ── Behavioural tests with stubbed az and curl (no Azure calls) ───────────────

setup_stubs() {
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/work"
  cat > "$BATS_TEST_TMPDIR/bin/az" <<'MOCK'
#!/usr/bin/env bash
case "$1 $2" in
  "functionapp show")         echo "func.example.net" ;;
  "functionapp identity")     echo "principal-123" ;;
  "keyvault secret")          echo "secret-value" ;;
  "account get-access-token") echo "token-abc" ;;
esac
exit 0
MOCK
  cat > "$BATS_TEST_TMPDIR/bin/curl" <<'MOCK'
#!/usr/bin/env bash
method=GET; url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    https://*) url="$1"; shift ;;
    *) shift ;;
  esac
done
echo "$method $url" >> "$CURL_LOG"
case "$method $url" in
  "GET https://func.example.net/api/health") printf '%s\n%s' "$HEALTH_BODY" "$HEALTH_CODE" ;;
  "GET https://apim.example.net/api/health") printf '{}\n%s' "${APIM_CODE:-200}" ;;
  "GET https://acct.documents.azure.com/dbs/db/colls/coll") printf '{"partitionKey":{"paths":["/pk"]}}\n200' ;;
  "POST https://acct.documents.azure.com/dbs/db/colls/coll/docs") printf '{}\n%s' "${COSMOS_CREATE_CODE:-201}" ;;
  "GET https://acct.documents.azure.com/dbs/db/colls/coll/docs/"*) printf '{}\n200' ;;
  "DELETE https://acct.documents.azure.com/dbs/db/colls/coll/docs/"*) printf '\n204' ;;
  "POST https://sb.servicebus.windows.net/q/messages") printf '\n%s' "${SB_CODE:-201}" ;;
  *) printf '\n404' ;;
esac
MOCK
  chmod +x "$BATS_TEST_TMPDIR/bin/az" "$BATS_TEST_TMPDIR/bin/curl"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  export HEALTH_BODY='{"status":"ok"}' HEALTH_CODE=200
  : > "$CURL_LOG"
  cd "$BATS_TEST_TMPDIR/work"
}

BASE_ARGS=(--resource-group rg-orders-compute-dev-aue --environment dev --function-app-name fa --key-vault-name kv)

@test "smoke-test.sh passes when health returns 200 {\"status\":\"ok\"}" {
  setup_stubs
  run bash "$SCRIPT" "${BASE_ARGS[@]}"
  [ "$status" -eq 0 ]
  grep -q "^## Status: PASSED" outputs/deployment-validation/smoke-test-report.md
}

@test "smoke-test.sh fails when /api/health is missing (404)" {
  setup_stubs
  export HEALTH_CODE=404
  run bash "$SCRIPT" "${BASE_ARGS[@]}"
  [ "$status" -eq 1 ]
  grep -q "^## Status: FAILED" outputs/deployment-validation/smoke-test-report.md
}

@test "smoke-test.sh checks the APIM gateway health URL" {
  setup_stubs
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --apim-gateway-url https://apim.example.net
  [ "$status" -eq 0 ]
  grep -q "GET https://apim.example.net/api/health" "$CURL_LOG"
  export APIM_CODE=502
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --apim-gateway-url https://apim.example.net
  [ "$status" -eq 1 ]
}

@test "smoke-test.sh runs a Cosmos DB data-plane write/read/delete" {
  setup_stubs
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --cosmos-account-name acct --cosmos-database db --cosmos-container coll
  [ "$status" -eq 0 ]
  grep -q "POST https://acct.documents.azure.com/dbs/db/colls/coll/docs" "$CURL_LOG"
  grep -q "DELETE https://acct.documents.azure.com/dbs/db/colls/coll/docs/smoke-test-" "$CURL_LOG"
  grep -q "| Cosmos DB write/read/delete | PASS |" outputs/deployment-validation/smoke-test-report.md
}

@test "smoke-test.sh fails the Cosmos DB check when the create is rejected" {
  setup_stubs
  export COSMOS_CREATE_CODE=403
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --cosmos-account-name acct --cosmos-database db --cosmos-container coll
  [ "$status" -eq 1 ]
  grep -q "| Cosmos DB write/read/delete | FAIL |" outputs/deployment-validation/smoke-test-report.md
}

@test "smoke-test.sh Service Bus check passes only on HTTP 201" {
  setup_stubs
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --service-bus-namespace sb --service-bus-queue-name q
  [ "$status" -eq 0 ]
  grep -q "POST https://sb.servicebus.windows.net/q/messages" "$CURL_LOG"
  export SB_CODE=401
  run bash "$SCRIPT" "${BASE_ARGS[@]}" --service-bus-namespace sb --service-bus-queue-name q
  [ "$status" -eq 1 ]
  grep -q "| Service Bus message send | FAIL |" outputs/deployment-validation/smoke-test-report.md
}

@test "smoke scripts never call Cosmos documents through management.azure.com" {
  ! grep -rn "management.azure.com.*documents" "$BATS_TEST_DIRNAME/../../skills/smoke-testing"
}
