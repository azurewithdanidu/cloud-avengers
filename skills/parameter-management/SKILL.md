---
name: parameter-management
description: 'Create environment-specific .bicepparam files, one per group file per environment at outputs/bicep-templates/parameters/<env>/<group>.bicepparam, with environment-correct SKUs, replication, and capacity. Use when: writing or reviewing dev/staging/prod parameter files, choosing per-environment SKUs, or checking that every main.<group>.bicep has a matching parameter file. DO NOT USE FOR: header blocks, naming conventions, parameter decorators, or required outputs inside main.<group>.bicep (use bicep-generation).'
---

# Parameter Management Skill

## Purpose

Produce environment-specific parameter files so the same grouped Bicep files (`main.<group>.bicep`, laid out per `skills/module-organization/SKILL.md`) deploy consistently across dev, staging, and prod without manual value changes.

## When to Use

After the `main.<group>.bicep` files are written, before validation.

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section `5. Bicep Module Spec` lists each resource, its group, and its "Environment differences" |
| `outputs/bicep-templates/main.<group>.bicep` | Each group file declares the parameter names, types, and decorators its `.bicepparam` files must satisfy |
| Orchestrator inputs | Azure region (required, no default) and workload name |

## File layout (contract)

```
outputs/bicep-templates/
├── main.<group>.bicep
└── parameters/
    ├── dev/<group>.bicepparam
    ├── staging/<group>.bicepparam
    └── prod/<group>.bicepparam
```

There is exactly one `.bicepparam` file per group per environment, at `parameters/<env>/<group>.bicepparam`, and each starts with `using '../../main.<group>.bicep'`. There is no `parameters/<env>.bicepparam` file. CI/CD workflows (Phase 3c) and the deployer (Phase 3d) rely on this path.

## Process

1. **Enumerate deployed resources per group.** Read section `5. Bicep Module Spec` and the group assignment from `module-organization`. For each resource, look up which parameters it contributes in the **Service Parameter Catalog** below.
2. **Collect shared values.** `workload` and the Azure region come from the orchestrator; derive `regionAbbr` from the region per `skills/bicep-generation/references/naming-conventions.md`. Never invent a default region.
3. **Assemble one parameter set per group.** Every group's file sets `workload`, `environment`, `location`, `regionAbbr`, and `tags`, plus only the service-specific parameters for that group's resources. There is no `resourceGroupName` parameter: each group file computes `rg-<workload>-<group>-<env>-<regionAbbr>` itself.
4. **Apply environment sizing.** Use the catalog defaults unless the design document's "Environment differences" say otherwise.
5. **Write one file per group, per environment.** Skip a group entirely if the workload has no resources in it.
6. **Validate.** Run the shared validator owned by `module-organization` in syntax-only mode (see Scripts). Its what-if mode, which checks every `parameters/<env>/<group>.bicepparam` against its group file, runs in Phase 3d.

### Service Parameter Catalog

| Deployed Service | Group | Parameters to Add | Dev default | Staging default | Prod default |
|---|---|---|---|---|---|
| **Azure Functions** (Linux Consumption) | `compute` | `functionPlanSku` | `'Y1'` | `'Y1'` | `'Y1'` |
| **Azure Functions** (Flex Consumption) | `compute` | `functionPlanSku` | `'FC1'` | `'FC1'` | `'FC1'` |
| **Azure Functions** (Premium) | `compute` | `functionPlanSku` | `'EP1'` | `'EP1'` | `'EP2'` |
| **API Management** (fronting Functions) | `compute` | `apimSku`, `apimCapacity` | `'Consumption'`, `0` | `'StandardV2'`, `1` | `'StandardV2'`, `1` |
| **Container Apps** | `compute` | `containerAppCpu`, `containerAppMemory` | `'0.25'`, `'0.5Gi'` | `'0.5'`, `'1.0Gi'` | `'1.0'`, `'2.0Gi'` |
| **App Service** | `compute` | `appServicePlanSku` | `'B1'` | `'S2'` | `'P2v3'` |
| **Static Web Apps** | `compute` | `staticWebAppSku` | `'Free'` | `'Standard'` | `'Standard'` |
| **Blob Storage** | `data` | `storageReplication` | `'Standard_LRS'` | `'Standard_ZRS'` | `'Standard_GRS'` |
| **PostgreSQL / MySQL Flexible Server** | `data` | `databaseSku` | `'Standard_B1ms'` | `'Standard_D2ds_v5'` | `'Standard_D4ds_v5'` |
| **Cosmos DB** | `data` | `cosmosThroughputMode` | `'serverless'` | `'manual'` | `'autoscale'` |
| **Azure SQL Database** | `data` | `sqlSku` | `'Basic'` | `'S2'` | `'S4'` |
| **Azure Managed Redis** | `data` | `redisSku` | `'Balanced_B0'` | `'Balanced_B1'` | `'Balanced_B5'` |
| **Key Vault** | `security` | `keyVaultSku` | `'standard'` | `'standard'` | `'premium'` |
| **Service Bus** | `messaging` | `serviceBusSku` | `'Basic'` | `'Standard'` | `'Premium'` |
| **Event Hubs** | `messaging` | `eventHubsSku`, `eventHubsCapacity` | `'Basic'`, `1` | `'Standard'`, `2` | `'Premium'`, `4` |
| **Log Analytics** | `monitoring` | `logRetentionDays` | `30` | `60` | `90` |
| **Application Insights** | `monitoring` | (no separate SKU parameter) | n/a | n/a | n/a |
| **VNet + Private Endpoints** | `networking` | `vnetAddressPrefix` | `'10.0.0.0/16'` | `'10.1.0.0/16'` | `'10.2.0.0/16'` |

API Management defaults follow the maintainer decision: `Consumption` for dev, `StandardV2` for prod. Azure Cache for Redis (Basic/Standard/Premium) retires on September 30, 2028, so new parameter files use Azure Managed Redis SKUs.

### Generic `.bicepparam` Template

```bicepparam
using '../../main.<group>.bicep'   // e.g. ../../main.compute.bicep

// Shared identity (present in every group's parameter file)
param workload    = '<workload-short-name>'   // e.g. 'orders'
param environment = '<dev|staging|prod>'
param location    = '<azure-region>'          // from the orchestrator; no default
param regionAbbr  = '<region-code>'           // e.g. 'aue' for australiaeast
param tags = {
  Environment: '<dev|staging|prod>'
  Application: '<workload-short-name>'
}

// Compute group only
// param functionPlanSku    = '<Y1|FC1|EP1|EP2>'
// param apimSku            = '<Consumption|StandardV2>'
// param apimCapacity       = <0|1>
// param apimPublisherEmail = '<team-email>'

// Data group only
// param storageReplication   = '<Standard_LRS|Standard_ZRS|Standard_GRS>'
// param databaseSku          = '<Standard_B1ms|Standard_D2ds_v5|Standard_D4ds_v5>'
// param cosmosThroughputMode = '<serverless|manual|autoscale>'
// param sqlSku               = '<Basic|S2|S4>'
// param redisSku             = '<Balanced_B0|Balanced_B1|Balanced_B5>'

// Messaging group only
// param serviceBusSku     = '<Basic|Standard|Premium>'
// param eventHubsSku      = '<Basic|Standard|Premium>'
// param eventHubsCapacity = <1|2|4>

// Security group only
// param keyVaultSku = '<standard|premium>'

// Monitoring group only
// param logRetentionDays = <30|60|90>
```

### Filled Example: `parameters/dev/compute.bicepparam`

```bicepparam
using '../../main.compute.bicep'

param workload           = 'orders'
param environment        = 'dev'
param location           = '<azure-region>'      // Azure region confirmed by the orchestrator; never a default
param regionAbbr         = '<region-code>'
param tags = {
  Environment: 'dev'
  Application: 'orders'
}
param functionPlanSku    = 'Y1'
param apimSku            = 'Consumption'
param apimCapacity       = 0
param apimPublisherEmail = 'platform-team@example.com'
```

Repeat for every group under `parameters/dev/`, `parameters/staging/`, and `parameters/prod/` with the environment's catalog values (for example prod `data.bicepparam` uses `storageReplication = 'Standard_GRS'`).

## Rules

- Exactly one file per group per environment at `parameters/<env>/<group>.bicepparam`, with `using '../../main.<group>.bicep'`. Never mix parameters from two groups in one file.
- Every file sets `workload`, `environment`, `location`, `regionAbbr`, and `tags`. Never add a `resourceGroupName` parameter; the single resource group naming rule lives in `skills/bicep-generation/references/naming-conventions.md`.
- `location` always comes from the orchestrator's Azure region input.
- Never put secrets or passwords in `.bicepparam` files; `@secure()` parameters are supplied at deploy time by Phase 3d or read from Key Vault.
- Storage replication: LRS for dev, ZRS for staging, GRS for prod unless the design document says otherwise.
- Burstable SKUs for dev databases, General Purpose for prod; never swap these.

## Outputs

- `outputs/bicep-templates/parameters/dev/<group>.bicepparam`, one per deployed group
- `outputs/bicep-templates/parameters/staging/<group>.bicepparam`, one per deployed group
- `outputs/bicep-templates/parameters/prod/<group>.bicepparam`, one per deployed group

---

## Scripts

This skill ships no scripts. It uses the shared validator owned by `module-organization`:

| Script | Purpose |
|---|---|
| `../module-organization/scripts/validate-bicep.sh` | Shared validator (Bash). Syntax-only by default; what-if per `parameters/<env>/<group>.bicepparam` with `--environment`, `--location`, `--subscription` |
| `../module-organization/scripts/validate-bicep.ps1` | Shared validator (PowerShell 7+) |

Phase 3a runs it syntax-only and requires exit code 0:

```bash
bash skills/module-organization/scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates
```

The what-if mode fails when any group lacks a non-empty parameter file for the environment, and it runs in Phase 3d (`skills/what-if-validation/SKILL.md`) with the confirmed environment, region, and subscription.

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Bicep parameter files (.bicepparam) | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/parameter-files |
| Bicep parameter decorators | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/parameters#parameter-decorators |
| Secure parameters in Bicep | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/scenarios-secrets |
| Azure Functions hosting plans and SKUs | https://learn.microsoft.com/en-us/azure/azure-functions/functions-scale |
| Azure Blob Storage redundancy options | https://learn.microsoft.com/en-us/azure/storage/common/storage-redundancy |
| Azure Managed Redis tiers | https://learn.microsoft.com/azure/redis/overview |
| API Management tiers | https://learn.microsoft.com/azure/api-management/api-management-features |
| Azure Database for PostgreSQL SKUs | https://learn.microsoft.com/en-us/azure/postgresql/flexible-server/concepts-compute-storage |
| Azure Cosmos DB throughput modes | https://learn.microsoft.com/en-us/azure/cosmos-db/how-to-choose-offer |
| Azure Service Bus tiers | https://learn.microsoft.com/en-us/azure/service-bus-messaging/service-bus-premium-messaging |
| Azure Event Hubs pricing tiers | https://learn.microsoft.com/en-us/azure/event-hubs/event-hubs-faq#what-are-event-hubs-tiers |
| Log Analytics data retention | https://learn.microsoft.com/en-us/azure/azure-monitor/logs/data-retention-configure |
| Bicep what-if (Phase 3d) | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/deploy-what-if |

### Best Practices

- **Dev uses Consumption (Y1 or FC1), latency-sensitive prod uses Premium (EP2+) or Flex Consumption with always-ready instances** to avoid cold starts.
- **LRS for dev, ZRS for staging, GRS for prod:** GRS replicates data to a secondary region for disaster recovery but costs ~2× LRS. ZRS provides zone-level redundancy within a single region at a moderate premium.
- **Burstable SKUs for dev databases:** `Standard_B1ms` is sufficient for development but should never be used in production — it has limited CPU credits and will throttle under sustained load.
- **Log retention: 30/60/90 day pattern** is a common regulatory baseline. Increase to 365+ days if your workload has compliance requirements (HIPAA, PCI-DSS, SOC 2).
- **Never commit actual secret values in `.bicepparam` files.** Mark them `@secure()`; Phase 3d supplies them at deploy time or the template reads them from Key Vault.

---
