#!/usr/bin/env bats
# Unit tests for resolve-avm-version.sh. curl is mocked; no network access.

SCRIPT="$BATS_TEST_DIRNAME/../../skills/module-organization/scripts/resolve-avm-version.sh"

setup() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/curl" <<'MOCK'
#!/usr/bin/env bash
url="${!#}"
printf '%s\n' "$url" >> "$CURL_LOG"
[[ "${CURL_EXIT:-0}" -eq 0 ]] || exit "$CURL_EXIT"
printf '%b' "$CHANGELOG_BODY"
MOCK
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  export CURL_EXIT=0
  export CHANGELOG_BODY='# Changelog\n\n## Unreleased\n\n## 0.33.3\r\n\n- fix\n\n## 0.33.2 (2026-10-01)\n'
}

@test "resolve-avm-version.sh exists and is executable" {
  [ -f "$SCRIPT" ]
  [ -x "$SCRIPT" ]
}

@test "missing argument is a usage error (exit 2)" {
  run bash "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Usage"* ]]
}

@test "unknown flag and extra arguments are usage errors" {
  run bash "$SCRIPT" --weird-flag
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" web/site extra
  [ "$status" -eq 2 ]
}

@test "invalid module path is rejected before any network call" {
  run bash "$SCRIPT" 'Storage/../etc'
  [ "$status" -eq 2 ]
  [ ! -f "$CURL_LOG" ]
}

@test "prints the first released version and skips Unreleased" {
  run bash "$SCRIPT" storage/storage-account
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "0.33.3" ]
}

@test "resource module path without prefix resolves under avm/res" {
  run bash "$SCRIPT" web/site
  [ "$status" -eq 0 ]
  grep -q "/main/avm/res/web/site/CHANGELOG.md$" "$CURL_LOG"
}

@test "pattern and full avm paths are honoured" {
  run bash "$SCRIPT" ptn/authorization/resource-role-assignment
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" avm/res/api-management/service
  [ "$status" -eq 0 ]
  grep -q "/main/avm/ptn/authorization/resource-role-assignment/CHANGELOG.md$" "$CURL_LOG"
  grep -q "/main/avm/res/api-management/service/CHANGELOG.md$" "$CURL_LOG"
}

@test "fetch failure exits 1" {
  export CURL_EXIT=22
  run bash "$SCRIPT" web/site
  [ "$status" -eq 1 ]
  [[ "$output" == *"Could not fetch"* ]]
}

@test "CHANGELOG without a version heading exits 1" {
  export CHANGELOG_BODY='# Changelog\n\n## Unreleased\n'
  run bash "$SCRIPT" web/site
  [ "$status" -eq 1 ]
  [[ "$output" == *"No version heading"* ]]
}
