#!/usr/bin/env bash
# setup-oidc.sh — Create an Azure App Registration with Workload Identity Federation
#                 for GitHub Actions OIDC deployments.  No service principal secrets.
#
# Usage:
#   ./setup-oidc.sh <github-org> <github-repo> <environment> <subscription-id> [assignable-role-ids]
#
#   assignable-role-ids  Optional comma-separated role definition GUIDs that the pipeline may
#                        assign to managed identities (Bicep role assignments). Defaults to the
#                        data-plane roles used by the migration factory. Pass "none" to skip the
#                        Role Based Access Control Administrator assignment.
#
# Example:
#   ./setup-oidc.sh azurewithdanidu orders-app prod 00000000-0000-0000-0000-000000000000
#
# Group templates deploy at subscription scope and create their own resource groups, so the
# role assignments are made at subscription scope. Use a dedicated subscription per environment.
#
# Prerequisites: az login

set -euo pipefail

GITHUB_ORG="${1:?Arg 1 required: GitHub org}"
GITHUB_REPO="${2:?Arg 2 required: GitHub repo}"
ENVIRONMENT="${3:?Arg 3 required: GitHub environment (dev|staging|prod)}"
SUBSCRIPTION="${4:?Arg 4 required: Azure subscription ID}"
# Storage Blob Data Contributor/Reader, Key Vault Secrets User/Officer,
# Service Bus Data Sender/Receiver, Event Hubs Data Sender/Receiver, EventGrid Data Sender
DEFAULT_ASSIGNABLE="ba92f5b4-2d11-453d-a403-e96b0029c9fe,2a2b9908-6ea1-4ae2-8e65-a410df84e7d1,4633458b-17de-408a-b874-0445c86b69e6,b86a8fe4-44ce-4948-aee5-eccb2c155cd7,69a216fc-b8fb-44d8-bc22-1f3c2cd27a39,4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0,2b629674-e913-4c01-ae53-ef4638d8f975,a638d3c7-ab3a-418d-83e6-5f17a39d4fde,d5a91429-5739-47e2-a06b-3470a27159e7"
ASSIGNABLE="${5:-$DEFAULT_ASSIGNABLE}"

APP_NAME="gh-${GITHUB_REPO}-${ENVIRONMENT}"
SCOPE="/subscriptions/${SUBSCRIPTION}"
RBAC_ADMIN_ROLE="f58310d9-a9f6-439a-9e8d-f62e7b41a168" # Role Based Access Control Administrator

case "$ENVIRONMENT" in
  dev|staging|prod) ;;
  *) echo "ERROR: Environment must be dev, staging, or prod." >&2; exit 1 ;;
esac

CONDITION=""
if [[ "$ASSIGNABLE" != "none" ]]; then
  GUID_RE='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  IFS=',' read -r -a ROLE_IDS <<< "$ASSIGNABLE"
  for id in "${ROLE_IDS[@]}"; do
    [[ "$id" =~ $GUID_RE ]] || { echo "ERROR: invalid role definition GUID: $id" >&2; exit 1; }
  done
  LIST=$(IFS=','; echo "${ROLE_IDS[*]}" | sed 's/,/, /g')
  # Constrain role assignment write/delete to the listed roles (Azure ABAC, condition version 2.0)
  CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${LIST}})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${LIST}}))"
fi

echo "OIDC bootstrap: ${GITHUB_ORG}/${GITHUB_REPO}, environment ${ENVIRONMENT}, scope ${SCOPE} (subscription)"
echo "Creates an app, service principal, federated credential, a Contributor assignment, and"
if [[ -n "$CONDITION" ]]; then
  echo "a Role Based Access Control Administrator assignment constrained to: ${ASSIGNABLE}"
else
  echo "no role-assignment permissions (templates must not create role assignments)."
fi
if [[ ! -t 0 ]]; then
  echo "ERROR: Interactive human confirmation is required; OIDC bootstrap was not started." >&2
  exit 1
fi
read -r -p "Type APPROVE to bootstrap OIDC; any other response cancels: " CONFIRMATION
if [[ "$CONFIRMATION" != "APPROVE" ]]; then
  echo "ERROR: OIDC bootstrap cancelled." >&2
  exit 1
fi

echo "==> Creating app registration: ${APP_NAME}"
APP_ID=$(az ad app create --display-name "${APP_NAME}" --query appId -o tsv)
echo "    App ID (client ID): ${APP_ID}"

echo "==> Creating service principal"
SP_ID=$(az ad sp create --id "${APP_ID}" --query id -o tsv)
echo "    SP Object ID: ${SP_ID}"

echo "==> Assigning Contributor at subscription scope"
echo "    (subscription-scope deployments create their own resource groups)"
az role assignment create \
  --assignee-object-id "${SP_ID}" \
  --assignee-principal-type ServicePrincipal \
  --role "Contributor" \
  --scope "${SCOPE}" \
  --output none

if [[ -n "$CONDITION" ]]; then
  echo "==> Assigning Role Based Access Control Administrator at subscription scope (constrained)"
  echo "    (lets Bicep assign only the listed data-plane roles to managed identities)"
  az role assignment create \
    --assignee-object-id "${SP_ID}" \
    --assignee-principal-type ServicePrincipal \
    --role "${RBAC_ADMIN_ROLE}" \
    --scope "${SCOPE}" \
    --condition "${CONDITION}" \
    --condition-version "2.0" \
    --output none
fi

echo "==> Creating federated credential for environment: ${ENVIRONMENT}"
az ad app federated-credential create --id "${APP_ID}" --parameters - <<JSON
{
  "name": "gh-actions-${ENVIRONMENT}",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:${GITHUB_ORG}/${GITHUB_REPO}:environment:${ENVIRONMENT}",
  "audiences": ["api://AzureADTokenExchange"]
}
JSON

TENANT_ID=$(az account show --query tenantId -o tsv)

echo ""
echo "==> DONE. Add these values as GitHub repository secrets:"
echo ""
echo "    AZURE_CLIENT_ID       = ${APP_ID}"
echo "    AZURE_TENANT_ID       = ${TENANT_ID}"
echo "    AZURE_SUBSCRIPTION_ID = ${SUBSCRIPTION}"
echo ""
echo "    Resource group names come from each group deployment's resourceGroupName"
echo "    output (rg-<workload>-<group>-<env>-<regionAbbr>); no RG variable is needed here."
echo ""
echo "    See outputs/github-workflows/setup-oidc.md for full instructions."
