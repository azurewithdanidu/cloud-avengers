#!/usr/bin/env bash
# Assign an Azure built-in RBAC role, or a Cosmos DB data-plane role, to a managed identity or principal.
# Usage: assign-rbac.sh --principal-id <id> --scope <resource-id> --role <name-or-guid>
#                       [--subscription <id>] [--data-scope <cosmos-data-scope>]
#
# Friendly role name shortcuts (same as PowerShell version):
#   Azure RBAC (az role assignment create):
#     StorageBlobDataContributor, StorageBlobDataReader, KeyVaultSecretsUser,
#     KeyVaultSecretsOfficer, ServiceBusDataSender, ServiceBusDataReceiver,
#     Contributor, Reader
#   Cosmos DB for NoSQL data plane (az cosmosdb sql role assignment create):
#     CosmosDBDataContributor (00000000-0000-0000-0000-000000000002),
#     CosmosDBDataReader      (00000000-0000-0000-0000-000000000001)
#
# Cosmos DB data-plane roles are not Azure RBAC roles. For them, --scope must be the
# Cosmos DB account resource ID
#   /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.DocumentDB/databaseAccounts/<account>
# and --data-scope selects the data-plane scope ("/" for the whole account, the default,
# or "/dbs/<db>" or "/dbs/<db>/colls/<container>").

set -euo pipefail

PRINCIPAL_ID=""
SCOPE=""
ROLE=""
SUBSCRIPTION=""
DATA_SCOPE="/"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal-id)  PRINCIPAL_ID="$2"; shift 2 ;;
    --scope)         SCOPE="$2";        shift 2 ;;
    --role)          ROLE="$2";         shift 2 ;;
    --subscription)  SUBSCRIPTION="$2"; shift 2 ;;
    --data-scope)    DATA_SCOPE="$2";   shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

[[ -z "$PRINCIPAL_ID" ]] && { echo "ERROR: --principal-id is required"; exit 1; }
[[ -z "$SCOPE" ]]        && { echo "ERROR: --scope is required";        exit 1; }
[[ -z "$ROLE" ]]         && { echo "ERROR: --role is required";         exit 1; }

# Map friendly names → built-in role GUIDs
declare -A ROLE_MAP=(
  [StorageBlobDataContributor]="ba92f5b4-2d11-453d-a403-e96b0029c9fe"
  [StorageBlobDataReader]="2a2b9908-6ea1-4ae2-8e65-a410df84e7d1"
  [KeyVaultSecretsUser]="4633458b-17de-408a-b874-0445c86b69e6"
  [KeyVaultSecretsOfficer]="b86a8fe4-44ce-4948-aee5-eccb2c155cd7"
  [ServiceBusDataSender]="69a216fc-b8fb-44d8-bc22-1f3c2cd27a39"
  [ServiceBusDataReceiver]="4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0"
  [CosmosDBDataContributor]="00000000-0000-0000-0000-000000000002"
  [CosmosDBDataReader]="00000000-0000-0000-0000-000000000001"
  [Contributor]="b24988ac-6180-42a0-ab88-20f7382dd24c"
  [Reader]="acdd72a7-3385-48ef-bd42-f606fba81ae7"
)

RESOLVED_ROLE="${ROLE_MAP[$ROLE]:-$ROLE}"

IS_COSMOS=false
case "$RESOLVED_ROLE" in
  00000000-0000-0000-0000-000000000001|00000000-0000-0000-0000-000000000002) IS_COSMOS=true ;;
esac

COSMOS_RG=""
COSMOS_ACCOUNT=""
if [[ "$IS_COSMOS" == true ]]; then
  COSMOS_RE='^/subscriptions/[^/]+/resourceGroups/([^/]+)/providers/Microsoft\.DocumentDB/databaseAccounts/([^/]+)/?$'
  shopt -s nocasematch
  if [[ ! "$SCOPE" =~ $COSMOS_RE ]]; then
    shopt -u nocasematch
    echo "ERROR: $ROLE is a Cosmos DB data-plane role; --scope must be the Cosmos DB account resource ID" >&2
    exit 1
  fi
  shopt -u nocasematch
  COSMOS_RG="${BASH_REMATCH[1]}"
  COSMOS_ACCOUNT="${BASH_REMATCH[2]}"
  [[ "$DATA_SCOPE" == /* ]] || { echo "ERROR: --data-scope must start with /" >&2; exit 1; }
fi

SUB_ARGS=()
[[ -n "$SUBSCRIPTION" ]] && SUB_ARGS=(--subscription "$SUBSCRIPTION")

echo "==> Assigning role"
echo "    Role      : $ROLE ($RESOLVED_ROLE)"
echo "    Principal : $PRINCIPAL_ID"
echo "    Scope     : $SCOPE"
if [[ "$IS_COSMOS" == true ]]; then
  echo "    Type      : Cosmos DB data-plane role (account $COSMOS_ACCOUNT, data scope $DATA_SCOPE)"
fi

if [[ ! -t 0 ]]; then
  echo "ERROR: Interactive human confirmation is required; RBAC assignment was not started." >&2
  exit 1
fi
read -r -p "Type APPROVE to assign this role; any other response cancels: " CONFIRMATION
if [[ "$CONFIRMATION" != "APPROVE" ]]; then
  echo "ERROR: RBAC assignment cancelled." >&2
  exit 1
fi

if [[ "$IS_COSMOS" == true ]]; then
  # Idempotency: list this principal's Cosmos DB data-plane assignments (role definition ID, scope)
  if ! EXISTING_ROWS=$(az cosmosdb sql role assignment list \
      --account-name "$COSMOS_ACCOUNT" \
      --resource-group "$COSMOS_RG" \
      "${SUB_ARGS[@]}" \
      --query "[?principalId=='$PRINCIPAL_ID'].[roleDefinitionId, scope]" -o tsv); then
    echo "ERROR: Failed to check existing Cosmos DB role assignments; no assignment was created." >&2
    exit 1
  fi
  WANT_SCOPE="${SCOPE%/}"
  [[ "$DATA_SCOPE" != "/" ]] && WANT_SCOPE="${WANT_SCOPE}${DATA_SCOPE%/}"
  WANT_SCOPE="${WANT_SCOPE,,}"
  WANT_ROLE="${RESOLVED_ROLE,,}"
  while IFS=$'\t' read -r ROW_ROLE ROW_SCOPE; do
    [[ -z "$ROW_ROLE" ]] && continue
    ROW_ROLE="${ROW_ROLE,,}"
    ROW_SCOPE="${ROW_SCOPE%/}"
    if [[ ( "$ROW_ROLE" == "$WANT_ROLE" || "$ROW_ROLE" == */"$WANT_ROLE" ) && "${ROW_SCOPE,,}" == "$WANT_SCOPE" ]]; then
      echo "    Already assigned — skipping (idempotent)"
      exit 0
    fi
  done <<< "$EXISTING_ROWS"

  az cosmosdb sql role assignment create \
      --account-name "$COSMOS_ACCOUNT" \
      --resource-group "$COSMOS_RG" \
      --scope "$DATA_SCOPE" \
      --principal-id "$PRINCIPAL_ID" \
      --role-definition-id "$RESOLVED_ROLE" \
      "${SUB_ARGS[@]}" \
      --output none
  echo "    Done"
  exit 0
fi

# Check if assignment already exists (idempotent)
EXISTING=$(az role assignment list \
    --assignee "$PRINCIPAL_ID" \
    --role "$RESOLVED_ROLE" \
    --scope "$SCOPE" \
    "${SUB_ARGS[@]}" \
    --query "[0].id" -o tsv)

if [[ -n "$EXISTING" ]]; then
  echo "    Already assigned — skipping (idempotent)"
  exit 0
fi

az role assignment create \
    --assignee "$PRINCIPAL_ID" \
    --role "$RESOLVED_ROLE" \
    --scope "$SCOPE" \
    "${SUB_ARGS[@]}" \
    --output none

echo "    Done"
