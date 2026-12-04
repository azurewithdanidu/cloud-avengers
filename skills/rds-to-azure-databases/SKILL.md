---
name: rds-to-azure-databases
description: 'Engine-aware mapping of Amazon RDS, Aurora, ElastiCache, DocumentDB, Neptune, Keyspaces, and MemoryDB to Azure database services: Azure Database for PostgreSQL and MySQL flexible server, Azure SQL Database or Managed Instance, Oracle Database@Azure, Azure Managed Redis, Azure DocumentDB, and Azure Cosmos DB, including SKU sizing, high availability, Entra authentication, and private access. Use when the inventory contains AWS::RDS::*, AWS::DocDB::*, AWS::ElastiCache::*, AWS::Neptune::*, AWS::Cassandra::*, or AWS::MemoryDB::* resources, when choosing a target database in Phase 2, or when emitting database Bicep in Phase 3a.'
---

# RDS to Azure Databases Skill

## Purpose

Choose the Azure database service by source engine first, then size, protect, and connect it. This replaces generic "RDS maps to Azure SQL" guidance with an engine matrix so PostgreSQL stays PostgreSQL, MySQL stays MySQL, and caches go to Azure Managed Redis.

## When to Use

- `aws-inventory.json` contains RDS instances or clusters (any engine), Aurora, ElastiCache, DocumentDB, Neptune, Keyspaces, or MemoryDB
- Phase 2 writes the database rows of `design-document.md` and `service-mapping.md`
- Phase 3a emits database Bicep for a group
- Not for moving the data (use `data-migration`) and not for DynamoDB application rewrites (use `sdk-migration` with the Cosmos DB mapping)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Picks engine, tier, HA, auth, and network access per database |
| `iac-transformation` | 3a | Emits AVM Bicep with the chosen settings |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | `engine`, `engine_version`, `instance_class`, `allocated_storage_gb`, Multi-AZ, read replicas, parameter groups, encryption |
| `outputs/aws-migration-artifacts/assessment-report.md` | Downtime tolerance and blockers |
| `outputs/azure-architecture-output/design-document.md` | Phase 3a only: chosen targets |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup (`azure_target`, `avm_module`, `data_migration`) |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `design-document.md`, `service-mapping.md` in `outputs/azure-architecture-output/` | One row per database: engine and version, Azure service, tier and SKU, HA, backup retention, auth, network access, reason |
| 2 | `outputs/azure-architecture-output/data-migration-plan.md` | Hand-off to `data-migration` (method chosen per engine) |
| 3a | `outputs/bicep-templates/main.<group>.bicep`, `parameters/<env>/<group>.bicepparam` | AVM database modules |

## Procedure

1. For each database resource, call the catalogue:
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::RDS::DBCluster
   ```
   PowerShell: `lookup-service.ps1 -ResourceType AWS::RDS::DBCluster`. Exit code 3 routes the resource to the manual-migration checklist.
2. Read `engine` and `engine_version` from the inventory. Pick the target from the engine matrix in [references/database-engine-matrix.md](references/database-engine-matrix.md). The catalogue's service-level `azure_target` is a default only; the engine decides.
3. Check that the Azure service supports the source major version. If it does not, plan an upgrade and record it as a risk.
4. Size: map `instance_class` vCPU and memory to the nearest tier using the sizing rules in the reference. Map storage and IOPS.
5. Map availability: Multi-AZ to zone-redundant HA; read replicas to read replicas; Aurora global database to geo-replication or cross-region replicas (record gaps).
6. Map parameter groups: list every non-default parameter; mark each as server parameter, unsupported, or replaced.
7. Authentication: Microsoft Entra authentication with managed identities for applications; keep a local admin only for break-glass, with the password in Key Vault.
8. Network: private access (VNet integration or private endpoint) with public access disabled, per `azure-security-patterns`.
9. Hand off the migration method to `data-migration`.

## Rules

- Select by engine first; never move a PostgreSQL or MySQL source to Azure SQL unless the design records an explicit re-platform decision.
- ElastiCache (Redis, Valkey, Memcached) maps to Azure Managed Redis (maintainer decision). Do not target Azure Cache for Redis for new deployments.
- MemoryDB used as a system of record has no direct equivalent: design a persistent store (Cosmos DB or PostgreSQL) with Azure Managed Redis as a cache, and flag it.
- Oracle and engines with no managed Azure equivalent route to the manual-migration checklist with Oracle Database@Azure or VM hosting as options.
- Applications use managed identity tokens, not passwords in app settings.

## References

- [references/database-engine-matrix.md](references/database-engine-matrix.md): engine matrix, sizing, HA and parameter mapping, AVM modules, pitfalls, sources
