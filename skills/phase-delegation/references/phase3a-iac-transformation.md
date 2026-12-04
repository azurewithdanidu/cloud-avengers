# Phase 3a — IaC Transformation → `@iac-transformation`

**Copy-paste prompt**

```text
You are executing Phase 3a — IaC Transformation for the AWS-to-Azure migration factory.

Inputs:
- Azure Region (target, required): <AZURE_REGION>
- outputs/azure-architecture-output/design-document.md (read Section 5, Bicep Module Spec, in full before writing any files)
- outputs/azure-architecture-output/service-mapping.md
- outputs/aws-migration-artifacts/aws-inventory.json
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/bicep-templates/):
- outputs/bicep-templates/main.<group>.bicep for every group in Section 5
- outputs/bicep-templates/parameters/<env>/<group>.bicepparam for dev, staging, and prod, for every group
- outputs/bicep-templates/bicepconfig.json
- outputs/bicep-templates/README.md (conversion report: AVM module paths per resource, manual-tier and unmapped items, open questions)

Requirements:
1. Implement every resource described in Section 5 in its assigned group.
2. No local module files. Call AVM modules (br/public:avm/...) directly in each main.<group>.bicep. Every group file is subscription-scoped, creates its own resource group named rg-<workload>-<group>-<env>-<regionAbbr> (skills/bicep-generation/references/naming-conventions.md), and outputs resourceGroupName; the compute group also outputs functionAppName. There is no resourceGroupName parameter.
3. Use `existing` lookups for cross-group references, never module outputs across separate deployments.
4. Use <AZURE_REGION> as the location parameter value in every .bicepparam; never hard-code a region in a template.
5. Run skills/module-organization/scripts/validate-bicep.sh (or .ps1) without --environment (build and lint only) and require exit code 0 for every group. Do not run what-if or any Azure command; what-if and deployment belong to Phase 3d.
6. Never ask the user questions; you run in parallel with Phases 3b and 3c. Record open questions in outputs/bicep-templates/README.md and in the task plan. If Section 5 is incomplete or ambiguous for a resource, record it as a blocker in the task plan, mark the phase failed, and stop instead of guessing.
7. MCP failure path: if a required MCP server (microsoft-learn, aws-knowledge-mcp, azure-mcp) is missing, unauthenticated, or throttled after retries, stop, set your Phase 3a row to BLOCKED, and record the server key and failing call under ## Blockers.
8. Update only your Phase 3a row and Phase 3a task list in outputs/migration-task-plan.md.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/bicep-templates/main.*.bicep` | At least one group file; each declares `targetScope = 'subscription'`, uses only `br/public:avm/...` modules (no local `modules/*.bicep`), creates its resource group, has no `resourceGroupName` param, and declares `output resourceGroupName` (compute also `output functionAppName`) |
| `outputs/bicep-templates/parameters/{dev,staging,prod}/<group>.bicepparam` | One non-empty file per group per environment, each referencing `../../main.<group>.bicep` |
| `outputs/bicep-templates/bicepconfig.json` | Exists, valid JSON |
| `outputs/bicep-templates/README.md` | Conversion report: AVM module per resource, every manual-tier or unmapped item from `aws-inventory.json`/`service-mapping.md` listed as an open item, and any open questions |
| every group | `skills/module-organization/scripts/validate-bicep.sh` or `.ps1` (build and lint only, no `--environment`) exits 0; the orchestrator re-runs it |
