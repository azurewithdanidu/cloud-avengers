# Example: Direct AVM Module Call Inside `main.compute.bicep`

Excerpt of `main.compute.bicep`, not a separate local module file. The Function App is declared by calling the AVM module directly. The storage account and Application Insights it needs (owned by `main.data.bicep` and `main.monitoring.bicep`) are read through `existing` lookups in those groups' resource groups instead of module outputs.

```bicep
/*
  File: main.compute.bicep
  Purpose: Function Apps, App Service plans, API Management.
  Source: outputs/azure-architecture-output/design-document.md, section 5. Bicep Module Spec
  Inputs: workload, environment, location, regionAbbr, tags
  Outputs: resourceGroupName, functionAppResourceId, functionAppName, functionAppPrincipalId
  Notes: No hardcoded secrets, no inline resource-name interpolation, API versions 2023 or newer.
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

var resourceGroupName = 'rg-${workload}-compute-${environment}-${regionAbbr}'
var dataResourceGroupName = 'rg-${workload}-data-${environment}-${regionAbbr}'
var monitoringResourceGroupName = 'rg-${workload}-monitoring-${environment}-${regionAbbr}'

// Must match the formulas in main.data.bicep and main.monitoring.bicep exactly.
var storageAccountName = take('st${toLower(replace(workload, '-', ''))}${environment}${regionAbbr}', 24)
var appInsightsName = 'appi-${workload}-${environment}-${regionAbbr}'
var planName = 'asp-${workload}-${environment}-${regionAbbr}'
var functionAppName = 'func-${workload}-${environment}-${regionAbbr}'

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

resource existingStorage 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
  scope: resourceGroup(dataResourceGroupName)
}

resource existingAppInsights 'Microsoft.Insights/components@2020-02-02' existing = {
  name: appInsightsName
  scope: resourceGroup(monitoringResourceGroupName)
}

module plan 'br/public:avm/res/web/serverfarm:<version>' = {
  name: 'planAvmDeploy'
  scope: rg
  params: {
    name: planName
    location: location
    tags: tags
    skuName: 'Y1'
    kind: 'linux'
    reserved: true
  }
}

module functionApp 'br/public:avm/res/web/site:<version>' = {
  name: 'functionAppAvmDeploy'
  scope: rg
  params: {
    name: functionAppName
    location: location
    tags: tags
    kind: 'functionapp,linux'
    serverFarmResourceId: plan.outputs.resourceId
    managedIdentities: {
      systemAssigned: true
    }
    siteConfig: {
      linuxFxVersion: 'PYTHON|3.12'
      appSettings: [
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: existingAppInsights.properties.ConnectionString
        }
        {
          name: 'AzureWebJobsStorage__accountName'
          value: existingStorage.name
        }
      ]
    }
  }
}

output resourceGroupName string = rg.name
output functionAppResourceId string = functionApp.outputs.resourceId
output functionAppName string = functionApp.outputs.name
output functionAppPrincipalId string = functionApp.outputs.?systemAssignedMIPrincipalId ?? ''
```

The Function App identity still needs a data-plane role on the storage account; see `skills/module-organization/steps/05-pitfalls-checklist.md` item 4 for the cross-resource-group role assignment. For API Management in front of this Function App, see `skills/iac-transformation/references/api-gateway-to-apim.md`. Structure rules: [subscription-scope-pattern.md](subscription-scope-pattern.md).
