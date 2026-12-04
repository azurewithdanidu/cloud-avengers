# OIDC Authentication Setup (One-Time Per Environment)

Document these steps in `outputs/github-workflows/setup-oidc.md` for a human with Microsoft Entra ID and subscription role-assignment permissions to execute. Group templates deploy at subscription scope and create their own resource groups (`rg-<workload>-<group>-<env>-<regionAbbr>`), so the role assignments are subscription-scope. Use a dedicated subscription per environment where possible.

```bash
# 1. Create app registration
APP_ID=$(az ad app create --display-name "gh-<repo>-<env>" --query appId -o tsv)

# 2. Create service principal
SP_ID=$(az ad sp create --id $APP_ID --query id -o tsv)

# 3. Assign Contributor at subscription scope (deployments and resource group creation)
az role assignment create \
  --assignee-object-id $SP_ID --assignee-principal-type ServicePrincipal \
  --role "Contributor" \
  --scope /subscriptions/<subscription-id>

# 4. Only if templates create role assignments: Role Based Access Control Administrator,
#    constrained to the data-plane roles the templates assign (example: Storage Blob Data
#    Contributor and Key Vault Secrets User)
ROLES="ba92f5b4-2d11-453d-a403-e96b0029c9fe, 4633458b-17de-408a-b874-0445c86b69e6"
az role assignment create \
  --assignee-object-id $SP_ID --assignee-principal-type ServicePrincipal \
  --role "Role Based Access Control Administrator" \
  --scope /subscriptions/<subscription-id> \
  --condition-version "2.0" \
  --condition "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ROLES})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ROLES}))"

# 5. Create federated credential (repeat for each branch/environment)
az ad app federated-credential create --id $APP_ID --parameters - <<EOF
{
  "name": "gh-actions-<env>",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:<org>/<repo>:environment:<env>",
  "audiences": ["api://AzureADTokenExchange"]
}
EOF

# 6. Note these values for GitHub Secrets:
echo "AZURE_CLIENT_ID = $APP_ID"
echo "AZURE_TENANT_ID = $(az account show --query tenantId -o tsv)"
echo "AZURE_SUBSCRIPTION_ID = $(az account show --query id -o tsv)"
```

## Subject Filter Patterns

| Trigger | Subject string |
|---|---|
| Push to branch `main` | `repo:<org>/<repo>:ref:refs/heads/main` |
| GitHub Environment `prod` | `repo:<org>/<repo>:environment:prod` |
| Pull Request | `repo:<org>/<repo>:pull_request` |

## Required GitHub Secrets

Add these to GitHub Settings → Secrets and Variables → Actions:

| Secret | Scope | Value |
|---|---|---|
| `AZURE_CLIENT_ID` | Repo | App Registration client ID |
| `AZURE_TENANT_ID` | Repo | Azure AD tenant ID |
| `AZURE_SUBSCRIPTION_ID` | Repo | Target subscription ID |
| `STATIC_WEB_APP_TOKEN` | Environment | SWA deployment token (only when a frontend exists) |

Set the `AZURE_LOCATION` variable on each GitHub Environment to the target Azure region; never hard-code it in YAML.

## Workflow Permissions Block (Always Include)

```yaml
permissions:
  id-token: write   # Required for OIDC token request
  contents: read
```

## Login Step

```yaml
- name: Azure Login (OIDC)
  uses: azure/login@v2
  with:
    client-id: ${{ secrets.AZURE_CLIENT_ID }}
    tenant-id: ${{ secrets.AZURE_TENANT_ID }}
    subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
```
