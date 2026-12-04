# Data Migration Plan Template

File-level structure for `outputs/azure-architecture-output/data-migration-plan.md`, written in Phase 2. The per-store section format, method matrix, runbooks, and verification commands are owned by the `data-migration` skill ([../../data-migration/references/data-migration-runbooks.md](../../data-migration/references/data-migration-runbooks.md), "Plan Template"); do not define a second per-store format here. `design-document.md` Section 12 summarizes this file.

Nothing is copied in Phase 2. Data moves only in Phase 3d, after the approval record at `outputs/deployment/approval-record.md` lists data migration in its allowed write scope.

## Rules

- One per-store section for every store in the `## Data Migration Register` of `assessment-report.md` and every other stateful store in `aws-inventory.json` (S3, DynamoDB, RDS, Aurora, ElastiCache, DocumentDB, EFS, and any catalogue `data_migration` value other than `none`).
- Every store names its verification and rollback. A store without a plan is a Phase 2 blocker, not a silent omission.
- When no stateful store exists, the file still exists and the Stores section contains exactly the line `No data stores to migrate` (Phase 2 and Phase 3d gates look for this text).

## Template

```markdown
# Data Migration Plan

- Workload:
- AWS region(s):
- Azure region:
- Generated:
- Approval required before execution: outputs/deployment/approval-record.md

## Stores

| # | Source (AWS type, name) | Target (Azure service, name) | Method | Mode |
|---|---|---|---|---|

<!-- One section per store, in the data-migration skill's Plan Template format: -->
### <aws-resource-name> (<AWS::Type>) -> <azure-resource-name>

## Cutover
- Write freeze or dual-write approach:
- Final delta sync:
- DNS changes and TTL (lower TTL at least 24 hours before cutover):
- Application configuration switch:

## Rollback
- Global rollback triggers (validation failure, error-rate threshold, data mismatch):
- Rollback window (AWS sources stay untouched until verification passes):
- Rollback steps (DNS revert, configuration re-point):

## Risks and Open Questions
-
```
