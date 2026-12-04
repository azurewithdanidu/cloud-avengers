#!/usr/bin/env bats
# Unit tests for assign-rbac.sh

SCRIPT="$BATS_TEST_DIRNAME/../../skills/azure-auth-patterns/scripts/assign-rbac.sh"

@test "assign-rbac.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "assign-rbac.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "assign-rbac.sh fails with no args" {
  run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}

@test "assign-rbac.sh fails without --principal-id" {
  run bash "$SCRIPT" --scope /subscriptions/00000000 --role Reader
  [ "$status" -ne 0 ]
  [[ "$output" == *"principal-id"* ]]
}

@test "assign-rbac.sh fails without --scope" {
  run bash "$SCRIPT" --principal-id abc123 --role Reader
  [ "$status" -ne 0 ]
  [[ "$output" == *"scope"* ]]
}

@test "assign-rbac.sh fails without --role" {
  run bash "$SCRIPT" --principal-id abc123 --scope /subscriptions/00000000
  [ "$status" -ne 0 ]
  [[ "$output" == *"role"* ]]
}

@test "assign-rbac.sh contains StorageBlobDataContributor GUID" {
  grep -q "ba92f5b4-2d11-453d-a403-e96b0029c9fe" "$SCRIPT"
}

@test "assign-rbac.sh contains KeyVaultSecretsUser GUID" {
  grep -q "4633458b-17de-408a-b874-0445c86b69e6" "$SCRIPT"
}

@test "assign-rbac.sh contains Contributor GUID" {
  grep -q "b24988ac-6180-42a0-ab88-20f7382dd24c" "$SCRIPT"
}

@test "assign-rbac.sh is idempotent — checks existing assignments in source" {
  grep -q "role assignment list" "$SCRIPT"
}

@test "RBAC cannot run unattended even with piped approval" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\ntouch "$AZ_CALLED"\n' > "$BATS_TEST_TMPDIR/bin/az"
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export AZ_CALLED="$BATS_TEST_TMPDIR/az-called"
  run bash -c 'printf "APPROVE\n" | bash "$1" --principal-id principal --scope scope --role Reader' _ "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"human confirmation"* ]]
  [ ! -e "$AZ_CALLED" ]
}

# Cosmos DB data-plane path. A pseudo-terminal from `script` lets the test answer the
# interactive APPROVE prompt; the fake az records every call instead of reaching Azure.
COSMOS_SCOPE="/subscriptions/sub/resourceGroups/rg-orders-data-dev-aue/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-orders-dev"

setup_fake_az() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  export AZ_LOG="$BATS_TEST_TMPDIR/az.log"
  export AZ_LIST_OUTPUT="${1:-}"
  cat > "$BATS_TEST_TMPDIR/bin/az" <<'FAKE'
#!/usr/bin/env bash
echo "az $*" >> "$AZ_LOG"
if [[ "$*" == *"assignment list"* ]]; then printf '%b' "$AZ_LIST_OUTPUT"; fi
exit 0
FAKE
  chmod +x "$BATS_TEST_TMPDIR/bin/az"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

run_approved() {
  command -v script >/dev/null || skip "util-linux script is required for the pseudo-terminal"
  local cmd="bash '$SCRIPT'"
  local arg
  for arg in "$@"; do cmd+=" '$arg'"; done
  run bash -c 'printf "APPROVE\n" | script -qec "$1" /dev/null' _ "$cmd"
}

@test "assign-rbac.sh maps CosmosDBDataReader to the built-in data reader ID" {
  grep -q "00000000-0000-0000-0000-000000000001" "$SCRIPT"
}

@test "Cosmos role rejects a scope that is not a Cosmos DB account" {
  setup_fake_az
  run bash "$SCRIPT" --principal-id p --scope /subscriptions/sub/resourceGroups/rg --role CosmosDBDataContributor
  [ "$status" -ne 0 ]
  [[ "$output" == *"Cosmos DB account resource ID"* ]]
  [ ! -e "$AZ_LOG" ]
}

@test "Cosmos role uses az cosmosdb sql role assignment create, never az role assignment create" {
  setup_fake_az
  run_approved --principal-id principal-1 --scope "$COSMOS_SCOPE" --role CosmosDBDataContributor
  [ "$status" -eq 0 ]
  grep -q "az cosmosdb sql role assignment list --account-name cosmos-orders-dev --resource-group rg-orders-data-dev-aue" "$AZ_LOG"
  grep -q "az cosmosdb sql role assignment create --account-name cosmos-orders-dev --resource-group rg-orders-data-dev-aue --scope / --principal-id principal-1 --role-definition-id 00000000-0000-0000-0000-000000000002" "$AZ_LOG"
  run grep -q "^az role assignment" "$AZ_LOG"
  [ "$status" -ne 0 ]
}

@test "Cosmos role passes a container data scope" {
  setup_fake_az
  run_approved --principal-id principal-1 --scope "$COSMOS_SCOPE" --role CosmosDBDataReader --data-scope /dbs/orders/colls/items
  [ "$status" -eq 0 ]
  grep -q "create .* --scope /dbs/orders/colls/items --principal-id principal-1 --role-definition-id 00000000-0000-0000-0000-000000000001" "$AZ_LOG"
}

@test "Cosmos role skips creation when the assignment already exists" {
  setup_fake_az "${COSMOS_SCOPE}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002\t${COSMOS_SCOPE}\n"
  run_approved --principal-id principal-1 --scope "$COSMOS_SCOPE" --role CosmosDBDataContributor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already assigned"* ]]
  run grep -q "assignment create" "$AZ_LOG"
  [ "$status" -ne 0 ]
}

@test "Azure RBAC role still uses az role assignment create" {
  setup_fake_az
  run_approved --principal-id principal-1 --scope /subscriptions/sub/resourceGroups/rg --role Reader
  [ "$status" -eq 0 ]
  grep -q "^az role assignment create --assignee principal-1 --role acdd72a7-3385-48ef-bd42-f606fba81ae7" "$AZ_LOG"
  run grep -q "cosmosdb" "$AZ_LOG"
  [ "$status" -ne 0 ]
}
