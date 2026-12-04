# Step 4: Group Assignment and Cross-Group References

Requires: AVM module and version identified in [Step 2](02-select-avm-modules.md) and [Step 3](03-resolve-module-versions.md).

This skill owns the grouping rules. Other skills (`bicep-generation`, `parameter-management`, `iac-transformation`) link here instead of restating them.

There is no root `main.bicep` and no `modules/` folder. Every resource is assigned to one of a small number of grouped, subscription-scoped orchestrator files named `main.<group>.bicep`, and the AVM module for that resource is called directly inside that file.

## Default Groups

| Group file | Responsibility | Change frequency |
|---|---|---|
| `main.networking.bicep` | VNet, subnets, NSGs, private DNS zones, Front Door, Application Gateway | Rare |
| `main.security.bicep` | Key Vault, user-assigned managed identities, subscription or RG role assignments | Rare |
| `main.data.bicep` | Storage accounts, Cosmos DB, SQL, PostgreSQL, MySQL, Azure Managed Redis | Rare (stateful, handle with care) |
| `main.monitoring.bicep` | Log Analytics workspace, Application Insights, alerts | Rare |
| `main.messaging.bicep` | Service Bus, Event Grid, Event Hubs | Occasional |
| `main.compute.bicep` | Function Apps, App Service plans, Container Apps, Static Web Apps, and API Management fronting those apps | Frequent, isolated so app redeploys never touch stable infrastructure |

API Management sits in `compute` because its backends point at the Function Apps in the same file, so it can use their module outputs directly.

Adjust this default set when the workload justifies it (for example split `main.compute.bicep` into `main.compute-api.bicep` and `main.compute-jobs.bicep` if they redeploy independently, or merge `main.monitoring.bicep` into `main.security.bicep` for a very small workload). State the justification in `outputs/bicep-templates/README.md` when you deviate from the default set. Group names are lowercase letters, digits, and hyphens.

## One Resource Group Per Group File

Each group file creates and owns its own resource group, named by the single rule in `skills/bicep-generation/references/naming-conventions.md`:

```
rg-<workload>-<group>-<env>-<regionAbbr>      e.g. rg-orders-data-prod-aue
```

The name is computed inside the file from `workload`, the group name literal, `environment`, and `regionAbbr`. It is not a parameter, so it cannot drift between files or environments. Every group file outputs `resourceGroupName` so Phase 3d and Phase 4 read it from deployment outputs instead of asking for it.

## Per-Group File Skeleton

Every `main.<group>.bicep` is independently deployable and follows this shape:

```bicep
targetScope = 'subscription'

@description('Short workload identifier used in resource naming.')
@minLength(2)
param workload string

@description('Deployment environment.')
@allowed([
  'dev'
  'staging'
  'prod'
])
param environment string

@description('Azure region for every resource in this group. Supplied by the orchestrator; no default.')
param location string

@description('Short region code used in names, for example aue for australiaeast.')
@minLength(2)
param regionAbbr string

@description('Tags applied to every resource.')
param tags object

var resourceGroupName = 'rg-${workload}-data-${environment}-${regionAbbr}'
var storageAccountName = take('st${toLower(replace(workload, '-', ''))}${environment}${regionAbbr}', 24)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

// AVM module called directly. No local wrapper file.
module storageAccount 'br/public:avm/res/storage/storage-account:<version>' = {
  name: 'storageAccountAvmDeploy'
  scope: rg
  params: {
    name: storageAccountName
    location: location
    tags: tags
  }
}

output resourceGroupName string = rg.name
output storageAccountResourceId string = storageAccount.outputs.resourceId
output storageAccountName string = storageAccount.outputs.name
```

## Cross-Group References: `existing` Lookups, Not Module Outputs

Each group file is a separate top-level deployment, so `main.compute.bicep` cannot consume `main.data.bicep`'s module outputs. Recompute the owning group's resource group name and resource name with the same formula, and declare the resource as `existing` in that resource group:

```bicep
// Inside main.compute.bicep: Key Vault created by main.security.bicep
var securityResourceGroupName = 'rg-${workload}-security-${environment}-${regionAbbr}'
var keyVaultName = 'kv-${workload}-${environment}-${regionAbbr}'

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
  scope: resourceGroup(securityResourceGroupName)
}
```

To grant a compute identity a role on a resource in another group's resource group, call `br/public:avm/ptn/authorization/resource-role-assignment` with `scope: resourceGroup(<owning RG name>)` (see [Step 5](05-pitfalls-checklist.md), item 4).

This is intentional duplication (no shared helper files): copy the naming variables into every group file that needs them.

## Deployment Order

Deploy and re-validate group files in this sequence; later groups assume earlier groups already exist:

1. `main.networking.bicep`: no cross-group dependencies
2. `main.security.bicep`: may reference networking (private endpoint subnets)
3. `main.data.bicep`: may reference networking and security (private endpoints, CMK keys)
4. `main.monitoring.bicep`: no cross-group dependencies
5. `main.messaging.bicep`: may reference networking
6. `main.compute.bicep`: references security, data, monitoring, and messaging as needed

Phase 3a only generates and validates these files. Deployment in this order is Phase 3d (`azure-deployer`), behind the approval gate.

Next: [Step 5: Common Pitfalls Checklist](05-pitfalls-checklist.md)
