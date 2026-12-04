---
name: azure-auth-patterns
description: 'Authenticate Azure services to each other with Managed Identity, DefaultAzureCredential, Azure RBAC, and Cosmos DB data-plane roles instead of connection strings or access keys, and translate AWS IAM policies into Azure role assignments. Use when: rewriting boto3 credential code, adding identity blocks and role assignments to Bicep, mapping IAM roles and policies to Azure RBAC, or assigning a data-plane role with assign-rbac after human approval.'
---


# Azure Auth Patterns Skill

## Purpose

Replace all AWS IAM-based authentication patterns with Azure Managed Identity and RBAC, ensuring no long-lived credentials appear in code, environment variables, or configuration files.

## When to Use

- When rewriting Lambda handlers that call AWS services (boto3 clients) into Azure Function equivalents
- When writing Bicep RBAC role assignments
- When configuring app settings that reference downstream services
- Any time a service needs to authenticate to another Azure service

**When NOT to use:**
- Do not run `scripts/assign-rbac.*` against a live subscription without explicit user confirmation of the principal, scope, and role — it is a mutating, privileged operation (`az role assignment create` or `az cosmosdb sql role assignment create`), not a read-only check. Only azure-deployer runs it, after the approval record exists.
- Do not use this skill to grant `Owner` or subscription-scoped roles — see Rules below for least-privilege requirements.

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section 5 defines compute resources needing managed identity; Section 6 defines functions needing DefaultAzureCredential |
| `outputs/bicep-templates/` | Target Bicep files to add identity blocks and role assignments to |
| `source-app/app-code/lambda/` | Source handlers to understand which AWS IAM permissions must be mapped to Azure RBAC roles |



## Process

1. Enable system-assigned managed identity on every compute resource:
   ```bicep
   resource functionApp 'Microsoft.Web/sites@2023-01-01' = {
     identity: {
       type: 'SystemAssigned'
     }
     // ...
   }
   ```

2. Assign the minimum required RBAC role to the principal ID:
   ```bicep
   resource blobAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
     scope: storageAccount
     name: guid(resourceGroup().id, functionApp.id, 'blob-contributor')
     properties: {
       roleDefinitionId: subscriptionResourceId(
         'Microsoft.Authorization/roleDefinitions',
         'ba92f5b4-2d11-453d-a403-e96b0029c9fe'  // Storage Blob Data Contributor
       )
       principalId: functionApp.identity.principalId
       principalType: 'ServicePrincipal'
     }
   }
   ```

3. Reference Key Vault secrets in app settings — no SDK call needed at runtime:
   ```bicep
   resource appSettings 'Microsoft.Web/sites/config@2023-01-01' = {
     name: '${functionApp.name}/appsettings'
     properties: {
       'MY_SECRET': '@Microsoft.KeyVault(SecretUri=https://${keyVaultName}.vault.azure.net/secrets/MySecret/)'
     }
   }
   ```

**In Python (application code):**

4. Replace all boto3 clients with `DefaultAzureCredential`:
   ```python
   from azure.identity import DefaultAzureCredential
   from azure.storage.blob import BlobServiceClient

   credential = DefaultAzureCredential()
   blob_client = BlobServiceClient(
       account_url=f"https://{os.environ['STORAGE_ACCOUNT_NAME']}.blob.core.windows.net",
       credential=credential
   )
   ```

5. `DefaultAzureCredential` works locally (via `az login`) and in Azure (via managed identity) — no code changes between environments.

## RBAC Role Reference

| AWS Pattern | Azure Equivalent | Built-in Role | Role GUID |
|---|---|---|---|
| S3 read/write | Storage Blob Data Contributor | `ba92f5b4-2d11-453d-a403-e96b0029c9fe` |
| S3 read-only | Storage Blob Data Reader | `2a2b9908-6ea1-4ae2-8e65-a410df84e7d1` |
| Secrets Manager read | Key Vault Secrets User | `4633458b-17de-408a-b874-0445c86b69e6` |
| Secrets Manager write | Key Vault Secrets Officer | `b86a8fe4-44ce-4948-aee5-eccb2c155cd7` |
| SQS send | Azure Service Bus Data Sender | `69a216fc-b8fb-44d8-bc22-1f3c2cd27a39` |
| SQS receive | Azure Service Bus Data Receiver | `4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0` |
| DynamoDB read/write | Cosmos DB Built-in Data Contributor (Cosmos DB data-plane role) | `00000000-0000-0000-0000-000000000002` |
| DynamoDB read-only | Cosmos DB Built-in Data Reader (Cosmos DB data-plane role) | `00000000-0000-0000-0000-000000000001` |

The two Cosmos DB rows are Cosmos DB for NoSQL data-plane role definitions, not Azure RBAC roles. Assign them with `az cosmosdb sql role assignment create` (scope `/`, `/dbs/<db>`, or `/dbs/<db>/colls/<container>`) or in Bicep with `Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments`; `az role assignment create` and `Microsoft.Authorization/roleAssignments` cannot assign them ([Cosmos DB data-plane RBAC](https://learn.microsoft.com/azure/cosmos-db/how-to-connect-role-based-access-control), [built-in data-plane roles](https://learn.microsoft.com/azure/cosmos-db/reference-data-plane-security)).

```bicep
resource cosmosDataContributor 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2024-05-15' = {
  parent: cosmosAccount
  name: guid(cosmosAccount.id, functionApp.id, '00000000-0000-0000-0000-000000000002')
  properties: {
    roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002'
    principalId: functionApp.identity.principalId
    scope: cosmosAccount.id
  }
}
```

## IAM Policy Translation

Translate each IAM role and policy in `aws-inventory.json` with [references/iam-to-rbac.md](references/iam-to-rbac.md): Allow statements become role assignments at the narrowest scope, explicit Deny becomes Azure Policy or deny assignments, conditions become ABAC conditions where supported, resource policies become resource-scope assignments, and permission boundaries have no direct equivalent.

## Rules

- **Never use storage account keys or connection strings** — always Storage Blob Data Contributor/Reader via managed identity.
- **Never use Service Bus connection strings** — always Azure Service Bus Data Sender/Receiver roles.
- **Never use Key Vault access policies** — always RBAC (Key Vault Secrets Officer/User).
- **Never store credentials in environment variables** — use Key Vault references in app settings (`@Microsoft.KeyVault(...)`).
- **Never hardcode subscription IDs, tenant IDs, or client IDs** in application code — read from `os.environ`.
- **Always use `DefaultAzureCredential`** in Python, not `ClientSecretCredential` or `ManagedIdentityCredential` directly.

## Outputs

- Bicep files with `identity: { type: 'SystemAssigned' }` on all compute resources
- Bicep `roleAssignment` resources for every service-to-service access requirement
- Python files importing `DefaultAzureCredential` with no boto3 credential patterns

---

## Scripts

| Script | Purpose |
|---|---|
| `scripts/assign-rbac.ps1` | Idempotent RBAC role assignment with pre-populated built-in role GUIDs |
| `scripts/assign-rbac.sh` | Bash counterpart with the same role shortcuts and idempotency check |

**Approval gate:** this script calls `az role assignment create` (or `az cosmosdb sql role assignment create` for Cosmos DB data-plane roles) and mutates live Azure state.
Confirm the principal ID, scope, and role with the user before running it — do not invoke it as an
unattended step of code generation or refactoring. Both scripts require an interactive `APPROVE`
response before Azure calls; do not supply it on the user's behalf. PowerShell `-WhatIf` returns
without Azure calls. Host-enforced tool permissions remain necessary to prevent an agent from
automating consent or invoking Azure directly.

Use to assign any built-in role to a managed identity:

```powershell
./scripts/assign-rbac.ps1 `
    -PrincipalId "<managed-identity-object-id>" `
    -Scope "/subscriptions/<sub>/resourceGroups/<rg>" `
    -Role "StorageBlobDataContributor"
```

Pre-defined role shortcuts: `StorageBlobDataContributor`, `StorageBlobDataReader`, `KeyVaultSecretsUser`, `KeyVaultSecretsOfficer`, `ServiceBusDataSender`, `ServiceBusDataReceiver`, `CosmosDBDataContributor`, `CosmosDBDataReader`, `Contributor`, `Reader`.

For `CosmosDBDataContributor` and `CosmosDBDataReader` the scripts call `az cosmosdb sql role assignment create` instead of `az role assignment create`. Pass the Cosmos DB account resource ID as the scope and, optionally, a data-plane scope:

```bash
bash scripts/assign-rbac.sh --principal-id <object-id> \
  --scope /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.DocumentDB/databaseAccounts/<account> \
  --role CosmosDBDataContributor --data-scope /dbs/<db>/colls/<container>
```

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Managed identities overview | https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/overview |
| System-assigned vs user-assigned identity | https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/managed-identity-best-practice-recommendations |
| Azure RBAC overview | https://learn.microsoft.com/en-us/azure/role-based-access-control/overview |
| Azure built-in roles reference | https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles |
| Storage built-in roles | https://learn.microsoft.com/en-us/azure/storage/blobs/authorize-access-azure-active-directory |
| Key Vault RBAC roles | https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide |
| Service Bus RBAC roles | https://learn.microsoft.com/en-us/azure/service-bus-messaging/authenticate-application |
| Cosmos DB data-plane RBAC (CLI and Bicep) | https://learn.microsoft.com/azure/cosmos-db/how-to-connect-role-based-access-control |
| Cosmos DB built-in data-plane roles | https://learn.microsoft.com/azure/cosmos-db/reference-data-plane-security |
| DefaultAzureCredential (Python) | https://learn.microsoft.com/en-us/python/api/azure-identity/azure.identity.defaultazurecredential |
| DefaultAzureCredential (JS/TS) | https://learn.microsoft.com/en-us/javascript/api/@azure/identity/defaultazurecredential |
| DefaultAzureCredential (Java) | https://learn.microsoft.com/en-us/java/api/com.azure.identity.defaultazurecredential |
| Key Vault references in App Service | https://learn.microsoft.com/en-us/azure/app-service/app-service-key-vault-references |
| Bicep role assignment resource | https://learn.microsoft.com/en-us/azure/templates/microsoft.authorization/roleassignments |

### Best Practices

- **Principle of least privilege:** Always assign the most specific built-in role — never `Contributor` or `Owner` when a data-plane role (`Storage Blob Data Contributor`, `Key Vault Secrets User`) is available.
- **System-assigned vs user-assigned:** Prefer system-assigned for 1:1 resource-to-identity mapping. Use user-assigned when the same identity must be shared by multiple resources (e.g., a fleet of Container App replicas).
- **`DefaultAzureCredential` chain:** Works seamlessly across `az login` (dev), Managed Identity (Azure), and environment variables (CI). Never switch to `ManagedIdentityCredential` directly — it breaks local development.
- **RBAC over access policies:** For Key Vault, always enable `enableRbacAuthorization: true` — access policies are a legacy mechanism that cannot be audited via Azure Policy.
- App settings using `@Microsoft.KeyVault(...)` references, not plain secret values

---

## Runtime Detection

Run from this skill directory. Use Bash first; otherwise PowerShell 7+. The PowerShell script requires version 7 and does not support Windows PowerShell 5.1.

| Priority | Runtime | Condition | Script |
|---|---|---|---|
| 1 (preferred) | Bash | Bash 4+, Azure CLI, interactive terminal | `bash scripts/assign-rbac.sh --principal-id <id> --scope <scope> --role <role> [--data-scope <path>]` |
| 2 | PowerShell 7+ | `pwsh`, Azure CLI, interactive host | `pwsh -File scripts/assign-rbac.ps1 -PrincipalId <id> -Scope <scope> -Role <role> [-DataScope <path>]` |

If neither runtime is available, stop and report the missing prerequisite.
