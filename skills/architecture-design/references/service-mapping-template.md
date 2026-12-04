# Service Mapping Template

Template for `outputs/azure-architecture-output/service-mapping.md`. This is the per-resource companion to `design-document.md` Section 3: Section 3 summarizes per service; this file has one row per discovered AWS resource and must not contradict Section 3.

## Population Rules

- Cover every resource in `aws-inventory.json` and every entry in `unmapped-resources.md`. Two Lambda functions get two rows.
- Take the Azure target, AVM module, and tier from `skills/aws-to-azure-mapping/scripts/lookup-service.{sh,ps1}` (backed by `references/service-catalogue.json`). Exit code 3 (not in catalogue) or tier `manual` means the row goes to Open Items and the manual-migration checklist (`skills/migration-assessment/references/manual-migration-checklist.md`).
- Take the Complexity column from the Service Complexity Matrix in `assessment-report.md`; do not re-score.
- Never leave the Azure Equivalent blank; route unknowns to Open Items with a reason.

## Template

```markdown
# AWS to Azure Service Mapping

- Migration: <workload name>
- Generated: <ISO date>
- Azure region: <region>
- Sources: outputs/aws-migration-artifacts/aws-inventory.json, assessment-report.md, unmapped-resources.md

## Summary

| Metric | Value |
|---|---|
| Total AWS resources mapped | |
| Catalogue tier full | |
| Catalogue tier partial | |
| Catalogue tier manual or not in catalogue (see Open Items) | |

## Service Mapping Table

| AWS Resource Type | Resource Name / ID | Region | AWS Configuration | Azure Equivalent | AVM Module | Azure SKU / Tier | Catalogue Tier | Configuration Differences | Data Migration | Complexity |
|---|---|---|---|---|---|---|---|---|---|---|

## Configuration Differences by Service

### <AWS Service> to <Azure Equivalent>
- What changes operationally:
- What changes in application code:
- What has no direct equivalent:

## Open Items (manual or no clear Azure equivalent)

| AWS Resource Type / Feature | Reason | Microsoft Learn source | Recommended approach | Manual checklist owner |
|---|---|---|---|---|

## Migration Considerations Summary

- Cross-cutting considerations (IAM to RBAC, VPC to VNet, data migration sequencing):
- Items from the assessment Risk Register that need special sequencing:
```
