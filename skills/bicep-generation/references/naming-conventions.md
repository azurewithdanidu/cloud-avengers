# Naming Convention Rules

This file is the single source of truth for Azure resource names, including resource groups. Other skills and agents link here instead of restating patterns.

Tokens:

| Token | Source | Example |
|---|---|---|
| `<workload>` | `workload` parameter (lowercase letters, digits, hyphens) | `orders` |
| `<group>` | Group file name: `networking`, `security`, `data`, `monitoring`, `messaging`, `compute`, or a justified custom group | `data` |
| `<env>` | `environment` parameter: `dev`, `staging`, `prod` | `prod` |
| `<regionAbbr>` | `regionAbbr` parameter, derived from the Azure region the orchestrator collected | `aue` |

## Resource groups (the only rule)

```
rg-<workload>-<group>-<env>-<regionAbbr>
```

Example: `rg-orders-data-prod-aue`. Each `main.<group>.bicep` computes this name inside the file (`var resourceGroupName = 'rg-${workload}-<group>-${environment}-${regionAbbr}'`), creates the resource group at subscription scope, and outputs `resourceGroupName`. Deployers, smoke tests, RBAC scripts, and workflows read the name from that output; nobody asks for a pre-existing resource group.

## Resources

| Resource type | Pattern | Example |
|---|---|---|
| Function App | `func-<workload>-<env>-<regionAbbr>` | `func-orders-dev-aue` |
| App Service plan / Functions plan | `asp-<workload>-<env>-<regionAbbr>` | `asp-orders-dev-aue` |
| API Management | `apim-<workload>-<env>-<regionAbbr>` | `apim-orders-dev-aue` |
| Container Apps environment | `cae-<workload>-<env>-<regionAbbr>` | `cae-orders-dev-aue` |
| Container App | `ca-<workload>-<app>-<env>` | `ca-orders-api-dev` |
| Storage account (3-24, lowercase alphanumeric) | `take('st<workload><env><regionAbbr>', 24)` with hyphens removed | `stordersdevaue` |
| Service Bus namespace | `sbns-<workload>-<env>-<regionAbbr>` | `sbns-orders-dev-aue` |
| Event Grid topic | `evgt-<workload>-<env>-<regionAbbr>` | `evgt-orders-dev-aue` |
| Event Hubs namespace | `evhns-<workload>-<env>-<regionAbbr>` | `evhns-orders-dev-aue` |
| Cosmos DB account | `cosmos-<workload>-<env>-<regionAbbr>` | `cosmos-orders-dev-aue` |
| PostgreSQL flexible server | `psql-<workload>-<env>-<regionAbbr>` | `psql-orders-dev-aue` |
| Azure SQL logical server | `sql-<workload>-<env>-<regionAbbr>` | `sql-orders-dev-aue` |
| Azure Managed Redis | `redis-<workload>-<env>-<regionAbbr>` | `redis-orders-dev-aue` |
| Key Vault (3-24 chars) | `take('kv-<workload>-<env>-<regionAbbr>', 24)` | `kv-orders-dev-aue` |
| Log Analytics workspace | `log-<workload>-<env>-<regionAbbr>` | `log-orders-dev-aue` |
| Application Insights | `appi-<workload>-<env>-<regionAbbr>` | `appi-orders-dev-aue` |
| Virtual network | `vnet-<workload>-<env>-<regionAbbr>` | `vnet-orders-dev-aue` |
| User-assigned identity | `id-<workload>-<purpose>-<env>` | `id-orders-api-dev` |

Prefixes follow the [Cloud Adoption Framework abbreviations](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/resource-abbreviations).

## Region abbreviations

Use a short, stable code per region and keep it identical across group files and environments. Common values: `australiaeast` = `aue`, `australiasoutheast` = `ause`, `eastus` = `eus`, `eastus2` = `eus2`, `westus2` = `wus2`, `westeurope` = `weu`, `northeurope` = `neu`, `uksouth` = `uks`, `southeastasia` = `sea`, `japaneast` = `jpe`. For other regions, record the chosen code in `outputs/bicep-templates/README.md`.

## Rules

- Compute names once in variables; never interpolate inside a resource `name:` property.
- Keep storage account and Key Vault names within their length limits with `take()`.
- Reuse the same `workload`, `env`, and `regionAbbr` tokens everywhere for reviewability.
- When a globally unique name collides, add a short suffix parameter; do not change the pattern ad hoc.
