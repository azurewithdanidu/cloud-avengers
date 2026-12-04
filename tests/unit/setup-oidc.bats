#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../../skills/github-actions-oidc/scripts/setup-oidc.sh"

@test "OIDC cannot run unattended even with piped approval" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\ntouch "$AZ_CALLED"\n' > "$BATS_TEST_TMPDIR/bin/az"
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export AZ_CALLED="$BATS_TEST_TMPDIR/az-called"
  run bash -c 'printf "APPROVE\n" | bash "$1" org repo dev subscription' _ "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"human confirmation"* ]]
  [ ! -e "$AZ_CALLED" ]
}

@test "OIDC role assignments are subscription-scope with a constrained RBAC administrator role" {
  command -v script >/dev/null || skip "util-linux script is required for the pseudo-terminal"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  export AZ_LOG="$BATS_TEST_TMPDIR/az.log"
  printf '#!/usr/bin/env bash\necho "az $*" >> "$AZ_LOG"\necho id-value\n' > "$BATS_TEST_TMPDIR/bin/az"
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  run bash -c 'printf "APPROVE\n" | script -qec "bash \"$1\" org repo dev sub-1" /dev/null' _ "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^az role assignment create' "$AZ_LOG")" -eq 2 ]
  grep -q -- "--role Contributor --scope /subscriptions/sub-1 " "$AZ_LOG"
  grep -q -- "--role f58310d9-a9f6-439a-9e8d-f62e7b41a168 --scope /subscriptions/sub-1 --condition" "$AZ_LOG"
  run grep -q "resourceGroups\|User Access Administrator" "$AZ_LOG"
  [ "$status" -ne 0 ]
}

@test "OIDC rejects an invalid assignable role GUID before any Azure call" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\ntouch "$AZ_CALLED"\n' > "$BATS_TEST_TMPDIR/bin/az"
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export AZ_CALLED="$BATS_TEST_TMPDIR/az-called"
  run bash "$SCRIPT" org repo dev sub-1 not-a-guid
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid role definition GUID"* ]]
  [ ! -e "$AZ_CALLED" ]
}
