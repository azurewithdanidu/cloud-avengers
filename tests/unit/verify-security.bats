#!/usr/bin/env bats
# Unit tests for verify-security.sh

SCRIPT="$BATS_TEST_DIRNAME/../../skills/azure-security-patterns/scripts/verify-security.sh"

@test "verify-security.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "verify-security.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "verify-security.sh fails with no args" {
  run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}

@test "verify-security.sh fails without --resource-group" {
  run bash "$SCRIPT" --subscription 00000000
  [ "$status" -ne 0 ]
  [[ "$output" == *"resource-group"* ]]
}

@test "verify-security.sh checks publicNetworkAccess in source" {
  grep -q "publicNetworkAccess" "$SCRIPT"
}

@test "verify-security.sh checks allowBlobPublicAccess in source" {
  grep -q "allowBlobPublicAccess" "$SCRIPT"
}

@test "verify-security.sh checks Key Vault softDelete in source" {
  grep -q "enableSoftDelete" "$SCRIPT"
}

@test "verify-security.sh checks Key Vault purgeProtection in source" {
  grep -q "enablePurgeProtection" "$SCRIPT"
}

@test "verify-security.sh checks Function App httpsOnly in source" {
  grep -q "httpsOnly" "$SCRIPT"
}

@test "verify-security.sh checks TLS version in source" {
  grep -qi "minTlsVersion\|tls" "$SCRIPT"
}

@test "verify-security.sh writes a security report" {
  grep -q "security-report" "$SCRIPT"
}

@test "verify-security.sh rejects unknown flags" {
  run bash "$SCRIPT" --totally-wrong-flag
  [ "$status" -ne 0 ]
}

@test "verify-security.sh records a compliant storage account as PASS only" {
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/work"
  cat > "$BATS_TEST_TMPDIR/bin/az" <<'MOCK'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "storage account show") echo '{"publicNetworkAccess":"Disabled","allowBlobPublicAccess":false,"supportsHttpsTrafficOnly":true,"encryption":{"requireInfrastructureEncryption":true}}' ;;
  "network nsg list") echo '[]' ;;
esac
exit 0
MOCK
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  cd "$BATS_TEST_TMPDIR/work"
  run bash "$SCRIPT" --resource-group rg-orders-data-dev-aue --storage-account-name st1
  [ "$status" -eq 0 ]
  grep -q "| Storage publicNetworkAccess | PASS |" outputs/deployment-validation/security-report.md
  run grep -c "| FAIL |" outputs/deployment-validation/security-report.md
  [ "$output" = "0" ]
}
