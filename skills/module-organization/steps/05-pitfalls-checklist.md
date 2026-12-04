# Step 5: Common Pitfalls Checklist

Run through these before declaring Bicep complete. Requires group files already written per [Step 4](04-group-assignment.md).

## 1. App Service Plan Must Set `kind` and `reserved` for Linux

```bicep
module plan 'br/public:avm/res/web/serverfarm:<version>' = {
  name: 'appPlanAvmDeploy'
  scope: rg
  params: {
    name: planName
    skuName: 'Y1'      // Linux Consumption; use 'FC1' for Flex Consumption
    kind: 'linux'      // REQUIRED for Linux
    reserved: true     // REQUIRED for Linux
  }
}
```

Omitting `kind: 'linux'` and `reserved: true` silently creates a Windows plan. The Function App deploys but fails at runtime.

## 2. Set the Python Runtime Explicitly

Default to Python 3.12 (never 3.9 or 3.10; at least the Lambda runtime version). Linux Consumption stops at 3.12, so use Flex Consumption for later versions. Re-check https://learn.microsoft.com/azure/azure-functions/supported-languages at generation time.

```bicep
// Linux Consumption or Premium
siteConfig: {
  linuxFxVersion: 'PYTHON|3.12'   // uppercase, pipe-separated
}

// Flex Consumption: runtime lives in functionAppConfig, not linuxFxVersion
functionAppConfig: {
  runtime: {
    name: 'python'
    version: '3.12'
  }
}
```

Azure falls back to an old runtime when `linuxFxVersion` is blank on a Consumption or Premium plan.

## 3. Storage Account Name Length (3 to 24 chars, lowercase alphanumeric only)

```bicep
var storageAccountName = take('st${toLower(replace(workload, '-', ''))}${environment}${regionAbbr}', 24)
```

No hyphens. Use this exact formula in every group file that references the account through an `existing` lookup.

## 4. Role Assignments Across Resource Groups

Each group has its own resource group, and a subscription-scoped file cannot declare an extension resource scoped to a resource in a resource group. Use one of:

- the `roleAssignments` parameter of the target resource's AVM module, when the principal already exists before that group deploys; or
- `br/public:avm/ptn/authorization/resource-role-assignment`, scoped to the owning resource group, when the principal is created later (for example a Function App identity granted access to a storage account in `data`):

```bicep
var dataResourceGroupName = 'rg-${workload}-data-${environment}-${regionAbbr}'

module functionStorageRole 'br/public:avm/ptn/authorization/resource-role-assignment:<version>' = {
  name: 'functionStorageRoleAvmDeploy'
  scope: resourceGroup(dataResourceGroupName)
  params: {
    resourceId: resourceId(subscription().subscriptionId, dataResourceGroupName, 'Microsoft.Storage/storageAccounts', storageAccountName)
    roleDefinitionId: 'ba92f5b4-2d11-453d-a403-e96b0029c9fe' // Storage Blob Data Contributor
    principalId: functionApp.outputs.?systemAssignedMIPrincipalId ?? ''
    principalType: 'ServicePrincipal'
  }
}
```

Role assignment `name` and `scope` must be computable at deployment start, so build them from naming variables, never from another group's outputs.

## 5. `targetScope = 'subscription'` and `scope: rg` on Every AVM Module Call

Every group file declares `targetScope = 'subscription'`, creates its own `rg`, and passes `scope: rg` (or `scope: resourceGroup(<other group RG>)` for cross-group role assignments) on every module call. Never use `resourceGroup().location` in these files; use the `location` parameter.

## 6. Duplicate Deployment ID: Append `Avm` to Module Names

Every module `name:` is an ARM nested deployment ID. Two AVM module calls in the same group file (or across group files deployed in the same run) must not share a name. Convention: `name: 'storageAccountAvmDeploy'`, `name: 'keyVaultAvmDeploy'`.

## 7. Known Breaking Version Changes

| Module | Version | Breaking Change |
|---|---|---|
| `avm/res/web/serverfarm` | `0.7.0` | `skuTier` removed; use `skuName` only |
| `avm/res/storage/storage-account` | `0.32.0` | `deleteRetentionPolicy.{enabled,days}` flattened to `deleteRetentionPolicyEnabled` and `deleteRetentionPolicyDays` |

Check the module CHANGELOG for anything newer before pinning a version.

## 8. Cross-Group Naming Drift

If a naming formula changes in one group file (including the resource group name), every other group file with an `existing` lookup for that resource breaks at deployment time with "resource not found", not at compile time. When changing a formula, grep every `main.*.bicep` file for the old pattern and update all of them in the same change.
