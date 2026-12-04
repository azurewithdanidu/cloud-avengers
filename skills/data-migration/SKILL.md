---
name: data-migration
description: 'Plan and run approved data transfer and cutover from AWS data stores to Azure: S3 to Blob Storage with AzCopy, RDS and Aurora to Azure databases with the engine migration service or Azure Database Migration Service, DynamoDB to Azure Cosmos DB, ElastiCache to Azure Managed Redis, with verification and rollback. Use when an inventory contains stateful stores (S3, DynamoDB, RDS, Aurora, ElastiCache, DocumentDB), when writing outputs/azure-architecture-output/data-migration-plan.md in Phase 2, or when Phase 3d must copy data after an approved deployment.'
---

# Data Migration Skill

## Purpose

Make sure no AWS data store is migrated as an empty Azure resource. In Phase 2 this skill produces a data migration plan per store (method, mode, downtime, verification, rollback). In Phase 3d it runs that plan, only after infrastructure deployment succeeded and only inside the write scope of an approval record.

## When to Use

- Phase 1 inventory lists S3 buckets, DynamoDB tables, RDS or Aurora clusters, ElastiCache, DocumentDB, or any catalogue entry whose `data_migration` is not `none`
- Phase 2 must write `outputs/azure-architecture-output/data-migration-plan.md`
- Phase 3d must copy data and verify it before cutover
- Not for choosing the target database engine (use `rds-to-azure-databases`) or for queue and stream backlogs (use `eventing-and-messaging`; messages are drained, not copied)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Writes the plan; never moves data |
| `azure-deployer` | 3d | Executes the plan after the approval gate; records results |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | Stores, sizes, item counts, engines, regions |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Writers and readers of each store (cutover order) |
| `outputs/aws-migration-artifacts/assessment-report.md` | Downtime tolerance, blockers |
| `outputs/azure-architecture-output/design-document.md` | Target resources and names |
| `outputs/deployment/approval-record.md` | Phase 3d only: environment, subscription, allowed write scope |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup (`data_migration`, `azure_target`) |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `outputs/azure-architecture-output/data-migration-plan.md` | One section per store using the template in [references/data-migration-runbooks.md](references/data-migration-runbooks.md) |
| 3d | `outputs/deployment/data-migration-report.md` (only when stores were migrated) | Commands run (secrets redacted), counts, checksums, verification result, cutover or rollback decision per store |
| 3d | `outputs/deployment/deployment-log.md` | One line: `Data migration: <n> stores VERIFIED` or `Data migration: SKIPPED (<reason>)` |

## Procedure

### Phase 2: plan (azure-architect)

1. For every resource in `aws-inventory.json`, look up its type in the catalogue:
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::DynamoDB::Table | jq -r '.data_migration, .azure_target'
   ```
   PowerShell: `pwsh skills/aws-to-azure-mapping/scripts/lookup-service.ps1 -ResourceType AWS::DynamoDB::Table`. Exit code 3 means the service is not catalogued: list the store under "Manual stores" in the plan and route it to `skills/migration-assessment/references/manual-migration-checklist.md`. Never drop it.
2. Classify by `data_migration`: a value starting with `none` means no data moves; `Assess with the manual-migration checklist` means manual (list it under "Manual stores" only when the resource holds persistent data, judged by `category` and the inventory); any other value names the method to plan. If no stores remain, write the plan with the single line `No data stores to migrate` and stop. Pick the method from the method matrix in [references/data-migration-runbooks.md](references/data-migration-runbooks.md) using the target engine chosen by `rds-to-azure-databases`.
3. Choose the mode per store: `offline` (stop writers, copy, verify, switch) when the assessment allows a maintenance window; `online` (bulk copy, then change replication, short cutover) otherwise. Record the downtime estimate.
4. Write the verification rule (counts plus checksum or sample hash) and the rollback rule (keep the AWS source read-write until verification passes; DNS or config switch back).
5. Order stores by dependency: data first, then the writers that consume it. Record credentials needed (AWS read-only keys for AzCopy or Data Factory, Azure Entra identity) as prerequisites. Never write secrets into the plan.
6. If a store has no viable method, mark it `BLOCKED` with the reason; do not invent a tool.

### Phase 3d: execute (azure-deployer)

1. Run only in `MODE: deploy` (see `skills/phase-delegation/references/phase3d-deployment.md`). Read `outputs/deployment/approval-record.md` (format in `skills/orchestration/references/approval-gates.md`). The row `Allowed write scope: data migration` must name each store; otherwise record `Data migration: SKIPPED (not approved)` in `deployment-log.md` and do not copy anything. Never ask the user; only the orchestrator does.
2. Confirm the infrastructure deployment for the target group succeeded and the target is empty or explicitly allowed to be overwritten.
3. Run the runbook for each store in plan order. Log every command (with secrets redacted), start and end time, and exit code.
4. Run the verification commands. If any check fails, do not cut over; follow the rollback rule and mark the store `FAILED`.
5. Write `outputs/deployment/data-migration-report.md`: one row per store with store, method, mode, source count, target count, checksum result, status (`VERIFIED`, `FAILED`, `SKIPPED`, `BLOCKED`), then the command log. Add the one-line summary to `deployment-log.md`.

## Rules

- No data moves without the Phase 3d approval record listing the store; Phase 2 and every other agent only plan. Workers never ask the user for approval.
- The AWS source stays unchanged and writable until verification passes and the user confirms cutover through the orchestrator.
- Use Microsoft Entra ID for Azure targets (`azcopy login`, managed identity, Entra auth on databases). SAS tokens and AWS keys come from the environment, never from committed files.
- A store marked `none` in the catalogue still gets a one-line entry stating why no data moves.
- If a required MCP or CLI is missing (`azcopy`, `az`), stop the store with `BLOCKED` and name the missing tool.

## References

- [references/data-migration-runbooks.md](references/data-migration-runbooks.md): method matrix, plan template, runbooks, verification, pitfalls, sources
- `skills/rds-to-azure-databases/SKILL.md`: target engine selection
