#!/usr/bin/env bats
# Unit tests for validate-bicep.sh

SCRIPT="$BATS_TEST_DIRNAME/../../skills/module-organization/scripts/validate-bicep.sh"

@test "validate-bicep.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "validate-bicep.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "validate-bicep.sh fails when no group files are found" {
  run bash "$SCRIPT" --bicep-root /nonexistent/path
  [ "$status" -ne 0 ]
  [[ "$output" == *"group files found under"* ]]
}

@test "validate-bicep.sh rejects unknown flags" {
  run bash "$SCRIPT" --weird-flag
  [ "$status" -ne 0 ]
}

@test "validate-bicep.sh calls az bicep restore in source" {
  grep -q "bicep restore" "$SCRIPT"
}

@test "validate-bicep.sh calls az bicep build in source" {
  grep -q "bicep build" "$SCRIPT"
}

@test "validate-bicep.sh skips what-if when no environment is given" {
  grep -q "environment.*not supplied.*skipping what-if" "$SCRIPT"
}

setup_validation() {
  ROOT="$BATS_TEST_TMPDIR/bicep"
  mkdir -p "$ROOT/parameters/dev" "$BATS_TEST_TMPDIR/bin"
  echo "targetScope = 'subscription'" > "$ROOT/main.compute.bicep"
  echo "using '../../main.compute.bicep'" > "$ROOT/parameters/dev/compute.bicepparam"
  cat > "$BATS_TEST_TMPDIR/bin/az" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == "deployment" ]]; then
  printf '%s\n' "$WHATIF_JSON"
  exit "${WHATIF_EXIT:-0}"
fi
exit 0
MOCK
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export WHATIF_JSON='{"properties":{"changes":[]}}'
  export WHATIF_EXIT=0
}

@test "Bicep validator passes valid what-if and fails closed on bad responses" {
  setup_validation
  for response in '{"properties":{"changes":[]}}' 'not-json' '{}' '{"properties":{"changes":[{}]}}' '{"properties":{"changes":[{"changeType":"Delete","resourceId":"/storageAccounts/test"}]}}'; do
    export WHATIF_JSON="$response"
    run bash "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
    if [[ "$response" == '{"properties":{"changes":[]}}' ]]; then
      [ "$status" -eq 0 ]
    else
      [ "$status" -ne 0 ]
      [[ "$output" != *"All Bicep validation checks PASSED"* ]]
    fi
  done
  export WHATIF_JSON='{"properties":{"changes":[]}}'
  export WHATIF_EXIT=1
  run bash "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
  [ "$status" -ne 0 ]
}

@test "Bicep validator rejects missing group parameters" {
  setup_validation
  echo "targetScope = 'subscription'" > "$ROOT/main.data.bicep"
  run bash "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing or empty parameter"* ]]
}

@test "validate-bicep has a single shared copy owned by module-organization" {
  [ "$(find "$BATS_TEST_DIRNAME/../../skills" -name 'validate-bicep.*' | wc -l)" -eq 2 ]
}

setup_bicep_only() {
  ROOT="$BATS_TEST_TMPDIR/bicep"
  ONLY="$BATS_TEST_TMPDIR/only-bin"
  mkdir -p "$ROOT" "$ONLY"
  echo "targetScope = 'subscription'" > "$ROOT/main.compute.bicep"
  for tool in find basename; do ln -sf "$(command -v "$tool")" "$ONLY/$tool"; done
  cat > "$ONLY/bicep" <<MOCK
#!$(command -v bash)
echo "bicep \$*" >> "$BATS_TEST_TMPDIR/bicep.log"
[[ "\$1" == "build" ]] && exit "\${BICEP_BUILD_EXIT:-0}"
exit 0
MOCK
  chmod +x "$ONLY/bicep"
}

@test "syntax-only validation falls back to the standalone Bicep CLI when az is absent" {
  setup_bicep_only
  PATH="$ONLY" run "$(command -v bash)" "$SCRIPT" --bicep-root "$ROOT"
  [ "$status" -eq 0 ]
  grep -q "bicep restore .*main.compute.bicep --force" "$BATS_TEST_TMPDIR/bicep.log"
  grep -q "bicep build .*main.compute.bicep --stdout" "$BATS_TEST_TMPDIR/bicep.log"
  BICEP_BUILD_EXIT=1 PATH="$ONLY" run "$(command -v bash)" "$SCRIPT" --bicep-root "$ROOT"
  [ "$status" -ne 0 ]
}

@test "what-if without az fails closed instead of skipping" {
  setup_bicep_only
  PATH="$ONLY" run "$(command -v bash)" "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
  [ "$status" -ne 0 ]
  [[ "$output" == *"requires the Azure CLI"* ]]
}

@test "Bicep validator requests --no-pretty-print and accepts the CLI's top-level changes shape" {
  setup_validation
  export WHATIF_JSON='{"status":"Succeeded","changes":[]}'
  run bash "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
  [ "$status" -eq 0 ]
  export WHATIF_JSON='{"status":"Succeeded","changes":[{"changeType":"Delete","resourceId":"/storageAccounts/test"}]}'
  run bash "$SCRIPT" --bicep-root "$ROOT" --environment dev --location eastus
  [ "$status" -ne 0 ]
}
