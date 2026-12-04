#!/usr/bin/env bats
# Unit tests for run-what-if.sh

SCRIPT="$BATS_TEST_DIRNAME/../../skills/what-if-validation/scripts/run-what-if.sh"

@test "run-what-if.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "run-what-if.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "run-what-if.sh fails with no args" {
  run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}

@test "run-what-if.sh fails without --location (no default region)" {
  run bash "$SCRIPT" --environment dev
  [ "$status" -ne 0 ]
  [[ "$output" == *"location"* ]]
}

@test "run-what-if.sh fails without --environment" {
  run bash "$SCRIPT" --location australiaeast --resource-group myRG
  [ "$status" -ne 0 ]
  [[ "$output" == *"environment"* ]]
}

@test "run-what-if.sh rejects invalid --environment value" {
  run bash "$SCRIPT" --location australiaeast --resource-group myRG --environment production
  [ "$status" -ne 0 ]
  [[ "$output" == *"dev, staging, or prod"* ]]
}

@test "run-what-if.sh rejects unknown flags" {
  run bash "$SCRIPT" --unknown-flag value
  [ "$status" -ne 0 ]
}

@test "run-what-if.sh references outputs/deployment-validation in source" {
  grep -q "outputs/deployment-validation" "$SCRIPT"
}

# ── Behavioural tests with a stubbed az (no Azure calls) ──────────────────────

setup_whatif() {
  ROOT="$BATS_TEST_TMPDIR/bicep"
  mkdir -p "$ROOT/parameters/dev" "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/work"
  echo "targetScope = 'subscription'" > "$ROOT/main.compute.bicep"
  echo "using '../../main.compute.bicep'" > "$ROOT/parameters/dev/compute.bicepparam"
  cat > "$BATS_TEST_TMPDIR/bin/az" <<'MOCK'
#!/usr/bin/env bash
echo "$*" >> "$AZ_LOG"
case "$1 $2 $3" in
  "deployment sub what-if") printf '%s\n' "$WHATIF_JSON"; [ -n "${WHATIF_STDERR:-}" ] && echo "$WHATIF_STDERR" >&2; exit "${WHATIF_EXIT:-0}" ;;
  "provider show --namespace") printf '%s\n' "$PROVIDER_LOCATIONS" ;;
  "policy state summarize") echo '{"results":{"nonCompliantResources":0}}' ;;
  "storage account list") echo 3 ;;
esac
exit 0
MOCK
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export AZ_LOG="$BATS_TEST_TMPDIR/az.log"
  export WHATIF_JSON='{"properties":{"changes":[{"changeType":"Create","resourceId":"/subscriptions/0/resourceGroups/rg-orders-compute-dev-aue/providers/Microsoft.Web/sites/func-orders-dev"}]}}'
  export WHATIF_EXIT=0
  export PROVIDER_LOCATIONS='["East US","Australia East"]'
  : > "$AZ_LOG"
  cd "$BATS_TEST_TMPDIR/work"
}

@test "run-what-if.sh runs at subscription scope without --resource-group" {
  setup_whatif
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT"
  [ "$status" -eq 0 ]
  grep -q "^deployment sub what-if" "$AZ_LOG"
  run grep -E "deployment group|policy state summarize.*--resource-group" "$AZ_LOG"
  [ "$status" -ne 0 ]
}

@test "run-what-if.sh blocks resource types not available in the target region" {
  setup_whatif
  export PROVIDER_LOCATIONS='["East US","West Europe"]'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Microsoft.Web/sites is not available in australiaeast"* ]]
}

@test "run-what-if.sh fails closed when what-if errors or returns invalid JSON" {
  setup_whatif
  export WHATIF_EXIT=1
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT"
  [ "$status" -eq 1 ]
  export WHATIF_EXIT=0 WHATIF_JSON='not-json'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT"
  [ "$status" -eq 1 ]
}

@test "run-what-if.sh blocks deletes of data resources" {
  setup_whatif
  export WHATIF_JSON='{"properties":{"changes":[{"changeType":"Delete","resourceId":"/subscriptions/0/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st1"}]}}'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Delete on data resource"* ]]
}

@test "run-what-if.sh writes only to --output-dir (Phase 3d uses outputs/deployment/what-if)" {
  setup_whatif
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir outputs/deployment/what-if
  [ "$status" -eq 0 ]
  [ -f outputs/deployment/what-if/what-if-compute-dev.json ]
  [ -f outputs/deployment/what-if/what-if-report.md ]
  [ ! -d outputs/deployment-validation ]
  grep -q "bicep build --file .* --stdout" "$AZ_LOG"
}

@test "run-what-if.sh requests JSON with --no-pretty-print and accepts the CLI's top-level changes shape" {
  setup_whatif
  export WHATIF_JSON='{"status":"Succeeded","changes":[{"changeType":"Create","resourceId":"/subscriptions/0/resourceGroups/rg-orders-compute-dev-aue/providers/Microsoft.Web/sites/func-orders-dev"}]}'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out
  [ "$status" -eq 0 ]
  grep -q "deployment sub what-if.*--no-pretty-print" "$AZ_LOG"
  jq -e '.properties.changes | length == 1' out/what-if-compute-dev.json
  export WHATIF_JSON='{"status":"Succeeded","changes":[{"changeType":"Delete","resourceId":"/subscriptions/0/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st1"}]}'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out
  [ "$status" -eq 1 ]
  [[ "$output" == *"Delete on data resource"* ]]
}

@test "run-what-if.sh defers groups whose dependencies are not deployed yet, and blocks them with --no-defer" {
  setup_whatif
  export WHATIF_EXIT=1 WHATIF_JSON='' WHATIF_STDERR='ERROR: (ResourceGroupNotFound) Resource group rg-orders-data-dev-aue could not be found.'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out
  [ "$status" -eq 0 ]
  [[ "$output" == *"[DEFERRED] compute"* ]]
  grep -q "DEFERRED" out/what-if-report.md
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out --group compute --no-defer
  [ "$status" -eq 1 ]
  [ -f out/what-if-report-compute.md ]
  export WHATIF_STDERR='ERROR: (InvalidTemplate) bad template'
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out
  [ "$status" -eq 1 ]
}

@test "run-what-if.sh --group validates only the named group" {
  setup_whatif
  echo "targetScope = 'subscription'" > "$ROOT/main.networking.bicep"
  echo "using '../../main.networking.bicep'" > "$ROOT/parameters/dev/networking.bicepparam"
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --output-dir out --group networking
  [ "$status" -eq 0 ]
  [ "$(grep -c '^deployment sub what-if' "$AZ_LOG")" -eq 1 ]
  grep -q "main.networking.bicep" "$AZ_LOG"
  run bash "$SCRIPT" --location australiaeast --environment dev --bicep-root "$ROOT" --group missing
  [ "$status" -eq 2 ]
}
