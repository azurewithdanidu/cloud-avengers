# Conversion Report Template (`outputs/bicep-templates/README.md`)

Write this file at the end of Phase 3a. Keep the headings exactly; write "None" under a heading with no entries.

```markdown
# Bicep Conversion Report

Status: COMPLETE | BLOCKED (<one-line reason>)
Validator: skills/module-organization/scripts/validate-bicep.sh, syntax-only, exit code <n>, <date>

## Sources

| Path | Type (cloudformation, sam, cdk-synth, serverless-package, live-only) |
|---|---|

## Group Set

| Group file | Resource group | Resources | Justification (only if not a default group) |
|---|---|---|---|

## AVM Modules

| Resource | Group | AVM module:version | Selected by (catalogue, design exception, pattern module) |
|---|---|---|---|

## Conversion Ledger

| Logical ID / inventory ID | CloudFormation type | Tier | Status (converted, folded, manual, live-only, not-needed) | Azure target / folded into | Notes |
|---|---|---|---|---|---|

## Manual Items

Resources not generated. Each links to skills/migration-assessment/references/manual-migration-checklist.md.

| Logical ID | Type | Reason | Suggested Azure target |
|---|---|---|---|

## Live-only Resources

Resources found in aws-inventory.json without a template, generated from inventory attributes (`source: live-only`).

## Raw Resources

Resources declared without an AVM module, with the API version used and why.

## Security Baselines

| Azure service | Baseline found (yes/no) | Controls applied (IDs) |
|---|---|---|

## Parameters

Parameter files written under parameters/<env>/<group>.bicepparam, region and regionAbbr used, and any @secure() parameters Phase 3d must supply.

## Open Questions

Numbered. Each states the resource, the decision needed, the default applied (if any), and whether it blocks Phase 3a.
```

Copy every open question into the Phase 3a section of `outputs/migration-task-plan.md` so the orchestrator can raise them with the user.
