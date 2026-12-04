# API Gateway to API Management (Azure Functions Backend)

Default mapping (maintainer decision): AWS API Gateway REST and HTTP APIs become Azure API Management fronting Azure Functions. SKU `Consumption` for dev and `StandardV2` for prod (`apimSku` and `apimCapacity` in `parameters/<env>/compute.bicepparam`). AVM module `avm/res/api-management/service`. A Functions-HTTP-only design (no APIM) is allowed only when section `5. Bicep Module Spec` of the design document records it as an exception.

API Management goes in `main.compute.bicep`, next to the Function Apps it fronts, so the backend can use the Function App module outputs.

## Feature mapping

| API Gateway | API Management |
|---|---|
| REST API / HTTP API | API (`apis[]`), `path` = base path |
| Resource + Method / Route | Operation (`operations[]`: `method`, `urlTemplate`) |
| Lambda proxy integration | Backend (`backends[]`) pointing at `https://<func>.azurewebsites.net/api`, selected with `set-backend-service` |
| Stage and stage variables | One APIM instance per environment; stage variables become named values or Function app settings |
| Usage plan + API key | Product + subscription (`subscriptionRequired: true`) |
| Lambda or Cognito authorizer | `validate-jwt` policy with Microsoft Entra ID (Entra External ID for customer identities) |
| Request validation, mapping templates | `validate-content` / `set-body` policies; complex VTL templates are manual items |
| Throttling | `rate-limit-by-key` / `quota-by-key` policies (Consumption has limited policy support; check before relying on it) |
| Custom domain + ACM certificate | `hostnameConfigurations` with a Key Vault certificate |
| WebSocket API | Not APIM: Azure Web PubSub (`avm/res/signal-r-service/web-pub-sub`) |

Lock the Function App down so only APIM can call it (function keys stored as an APIM named value, or Easy Auth with the APIM managed identity, or private networking on StandardV2). Record the chosen option in the README.

## Example (compiles with Bicep 0.49 and the module versions shown; re-resolve versions before use)

Inside `main.compute.bicep` (header, shared parameters, resource group, plan, and the `functionApp` module are as in `skills/bicep-generation/references/module-skeleton-example.md`):

```bicep
@description('APIM SKU: Consumption for dev, StandardV2 for prod.')
@allowed([
  'Consumption'
  'StandardV2'
])
param apimSku string

@description('APIM scale units: 0 for Consumption, 1 or more for StandardV2.')
@minValue(0)
param apimCapacity int

@description('Publisher email shown in the APIM developer portal.')
param apimPublisherEmail string

var apimName = 'apim-${workload}-${environment}-${regionAbbr}'

module apim 'br/public:avm/res/api-management/service:0.16.0' = {
  name: 'apimAvmDeploy'
  scope: rg
  params: {
    name: apimName
    location: location
    tags: tags
    sku: apimSku
    skuCapacity: apimCapacity
    publisherEmail: apimPublisherEmail
    publisherName: workload
    managedIdentities: {
      systemAssigned: true
    }
    backends: [
      {
        name: 'functions-backend'
        protocol: 'http'
        url: 'https://${functionApp.outputs.defaultHostname}/api'
        resourceId: '${az.environment().resourceManager}${substring(functionApp.outputs.resourceId, 1)}'
      }
    ]
    apis: [
      {
        name: 'orders-api'
        displayName: 'Orders API'
        path: 'orders'
        protocols: [
          'https'
        ]
        subscriptionRequired: true
        policies: [
          {
            format: 'rawxml'
            value: '<policies><inbound><base /><set-backend-service backend-id="functions-backend" /></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>'
          }
        ]
        operations: [
          {
            name: 'get-order'
            displayName: 'Get order'
            method: 'GET'
            urlTemplate: '/orders/{id}'
            templateParameters: [
              {
                name: 'id'
                type: 'string'
                required: true
              }
            ]
          }
        ]
      }
    ]
  }
}

output apimResourceId string = apim.outputs.resourceId
output apimName string = apim.outputs.name
output apimPrincipalId string = apim.outputs.?systemAssignedMIPrincipalId ?? ''
```

One operation per API Gateway method and resource path. Keep the health route (`GET /api/health`, anonymous on the Function App) reachable for Phase 3d and Phase 4 smoke tests, either directly on the Function App or through an APIM operation that does not require a subscription key.

## References

- [AVM api-management/service module](https://github.com/Azure/bicep-registry-modules/tree/main/avm/res/api-management/service)
- [Import an Azure Function App as an API in API Management](https://learn.microsoft.com/azure/api-management/import-function-app-as-api)
- [API Management tiers and features](https://learn.microsoft.com/azure/api-management/api-management-features)
