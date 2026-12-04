# Subscription-Scope Group File Pattern (Mandatory)

Every `main.<group>.bicep` file is subscription-scoped, creates its own resource group, and calls AVM modules directly. Group boundaries and the cross-group lookup rule are owned by `skills/module-organization/steps/04-group-assignment.md`; this file shows the required file shape.

## Why subscription scope

A resource-group-scoped template cannot create the resource group it deploys into; the group must exist first. Every group file creates its own resource group (`rg-<workload>-<group>-<env>-<regionAbbr>`, see [naming-conventions.md](naming-conventions.md)), so every group file is subscription-scoped and the deployer never needs a pre-existing resource group.

## Required structure for `main.<group>.bicep`

This example is `main.data.bicep`; the same shape applies to every group:

```bicep
/*
  File: main.data.bicep
  Purpose: Storage accounts, Cosmos DB, PostgreSQL.
  Source: outputs/azure-architecture-output/design-document.md, section 5. Bicep Module Spec
  Inputs: workload, environment, location, regionAbbr, tags, storageReplication
  Outputs: resourceGroupName, storageAccountResourceId, storageAccountName
  Notes: targetScope MUST be 'subscription'. Every AVM module call MUST carry scope: rg.
*/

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

@description('Short region code used in names, for example aue.')
@minLength(2)
param regionAbbr string

@description('Tags applied to every resource in this group.')
param tags object

@description('Storage replication SKU.')
@allowed([
  'Standard_LRS'
  'Standard_ZRS'
  'Standard_GRS'
  'Standard_GZRS'
])
param storageReplication string

var resourceGroupName = 'rg-${workload}-data-${environment}-${regionAbbr}'
var storageAccountName = take('st${toLower(replace(workload, '-', ''))}${environment}${regionAbbr}', 24)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module storageAccount 'br/public:avm/res/storage/storage-account:<version>' = {
  name: 'storageAccountAvmDeploy'
  scope: rg          // mandatory on every AVM module call
  params: {
    name: storageAccountName
    location: location
    tags: tags
    skuName: storageReplication
  }
}

output resourceGroupName string = rg.name
output storageAccountResourceId string = storageAccount.outputs.resourceId
output storageAccountName string = storageAccount.outputs.name
```

`main.compute.bicep` reads that storage account through an `existing` lookup in the data group's resource group, never through a module output; see [module-skeleton-example.md](module-skeleton-example.md).

## Required parameter file entries

Every `.bicepparam` file (one per group, per environment; see `skills/parameter-management/SKILL.md`) sets the shared identity parameters. There is no `resourceGroupName` parameter; the name is computed from these values.

```bicepparam
using '../../main.data.bicep'

param workload = 'orders'
param environment = 'dev'
param location = '<azure-region>' // Azure region confirmed by the orchestrator; never a default
param regionAbbr = '<region-code>'
param tags = {
  Environment: 'dev'
  Application: 'orders'
}
param storageReplication = 'Standard_LRS'
```

## Validation and deployment

- Phase 3a validates with `skills/module-organization/scripts/validate-bicep.sh` in syntax-only mode (restore and build every group file). It deploys nothing.
- Subscription-scope what-if and deployment, one group at a time in the order networking, security, data, monitoring, messaging, compute, belong to Phase 3d (`skills/what-if-validation/SKILL.md` and the `azure-deployer` agent) after the approval gate.
- Group-scope deployment commands cannot work for these files, because the resource group does not exist until the group file creates it.
