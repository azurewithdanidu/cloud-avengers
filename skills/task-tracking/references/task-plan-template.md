# Migration Task Plan: Initial Template

This is the only task-plan template. The orchestrator (`migration-project-manager`) and every worker agent use it. If `outputs/migration-task-plan.md` does not exist, create it with this full template and replace only the `<placeholder>` values in `## Migration Scope`.

```markdown
# Migration Task Plan

Generated: <UTC-ISO-8601>
Last Updated: <UTC-ISO-8601>
Current Resume Point: discovery

## Migration Scope

| Field | Value |
|---|---|
| AWS Account ID | <aws-account-id> |
| AWS Region | <aws-region> |
| Azure Region | <azure-region> |
| Azure Subscription ID | <collected before Phase 3d> |
| Target Environment | <collected before Phase 3d> |
| Source Application Root | `source-app/` |
| Output Root | `outputs/` |
| Generated Workflow Root | `outputs/github-workflows/` |

## Status Legend

| Symbol | Meaning |
|---|---|
| ⏳ | Not started |
| 🔄 | In progress |
| ✅ | Complete (artifacts verified) |
| ❌ | Failed (an artifact check or validator failed) |
| BLOCKED | Stopped on an external dependency: MCP server, credentials, tooling, or missing approval. See Blockers |
| SKIPPED | Not applicable to this workload (for example, no frontend). Reason recorded in the task list |

## Phase Summary

| Phase | Owner | Artifact Root | Status | Completed At |
|---|---|---|---|---|
| 1 — Discovery | aws-discovery | `outputs/aws-migration-artifacts/` | ⏳ | — |
| 2 — Architecture | azure-architect | `outputs/azure-architecture-output/` | ⏳ | — |
| 3a — IaC Transformation | iac-transformation | `outputs/bicep-templates/` | ⏳ | — |
| 3b — Code Refactor | code-refactor | `outputs/azure-functions/` | ⏳ | — |
| 3c — Pipeline Build | pipeline-builder-agent | `outputs/github-workflows/` | ⏳ | — |
| 3d — Deployment | azure-deployer | `outputs/deployment/` | ⏳ | — |
| 4 — Validation | deployment-validation | `outputs/validation-report.md` | ⏳ | — |

## Detailed Task List

### Phase 1 — AWS Discovery
- [ ] Enumerate live AWS resources in every enabled region through the `aws-mcp` server
- [ ] Write `outputs/aws-migration-artifacts/aws-inventory.json`
- [ ] Write `outputs/aws-migration-artifacts/dependency-graph.json`
- [ ] Write `outputs/aws-migration-artifacts/assessment-report.md`
- [ ] Write `outputs/aws-migration-artifacts/unmapped-resources.md`
- [ ] Run `validate-inventory` and record exit code 0

### Phase 2 — Azure Architecture
- [ ] Read all artifacts in `outputs/aws-migration-artifacts/`
- [ ] Write `outputs/azure-architecture-output/design-document.md` using `skills/architecture-design/references/design-document-template.md` (all 13 sections)
- [ ] Write `outputs/azure-architecture-output/service-mapping.md`
- [ ] Write `outputs/azure-architecture-output/cost-comparison.md` (cost-estimator skill)
- [ ] Write `outputs/azure-architecture-output/architecture-diagram-azure.md`
- [ ] Write `outputs/azure-architecture-output/data-migration-plan.md`

### Phase 3a — IaC Transformation
<!-- Replaced after Phase 2 with one task per resource in design-document Section 5 -->
- [ ] Write `outputs/bicep-templates/main.<group>.bicep` for each group, calling AVM modules directly (no local module files)
- [ ] Write `outputs/bicep-templates/parameters/<env>/<group>.bicepparam` for dev, staging, and prod
- [ ] Write `outputs/bicep-templates/bicepconfig.json`
- [ ] Run `skills/module-organization/scripts/validate-bicep.*` and record exit code 0 for every group

### Phase 3b — Code Refactor
<!-- Replaced after Phase 2 with one task per function in design-document Section 6 -->
- [ ] Write `outputs/azure-functions/function_app.py`, `host.json`, and `requirements.txt`
- [ ] Add anonymous `GET /api/health` returning HTTP 200 `{"status":"ok"}`
- [ ] Copy static assets to `outputs/frontend/` (only when Phase 1 found a static site; otherwise SKIPPED)
- [ ] Run `skills/sdk-migration/scripts/scan-aws-sdk.*` on `outputs/azure-functions/` and record exit code 0

### Phase 3c — Pipeline Build
<!-- Replaced after Phase 2 with one task per workflow in design-document Section 11.1 -->
- [ ] Write workflow files under `outputs/github-workflows/`
- [ ] Configure OIDC authentication in the workflow YAML
- [ ] Configure GitHub Environments for `dev`, `staging`, and `prod`

### Phase 3d — Deployment
- [ ] Run per-group what-if (no mutation) and record the summary in `outputs/deployment/deployment-log.md`
- [ ] Record human approval in `outputs/deployment/approval-record.md` (orchestrator)
- [ ] Deploy each group in dependency order
- [ ] Deploy the Function App code and confirm `GET /api/health` returns 200
- [ ] Deploy `outputs/frontend/` to Azure Static Web Apps (only when present; otherwise SKIPPED)
- [ ] Run approved data migration with the `data-migration` skill (only when `data-migration-plan.md` lists stores; otherwise SKIPPED)
- [ ] Write the final status to `outputs/deployment/deployment-log.md`

### Phase 4 — Validation
- [ ] Re-check Phase 1 through Phase 3d artifacts before validation starts
- [ ] Run read-only smoke and security checks against the deployed resources; save raw output under `outputs/deployment-validation/`
- [ ] Run data-changing smoke tests only inside the approved write scope; otherwise mark them SKIPPED
- [ ] Write `outputs/validation-report.md` with first line `## Status: PASSED` or `## Status: FAILED`

## Approvals

- None

## Blockers

- None
```

## Enriching Phase 3 and 3d Tasks After Phase 2

After Phase 2 passes, the orchestrator replaces the placeholder comment and generic first task in each Phase 3 section with concrete tasks read from `outputs/azure-architecture-output/design-document.md`:

| Section | Source | One task per item, in this format |
|---|---|---|
| Phase 3a | Section 5 (Bicep Module Spec), every `### 5.x` resource | `- [ ] Add <resource> (AVM <module>) to main.<group>.bicep` |
| Phase 3b | Section 6 (Function Rewrite Spec), every `### 6.x` function | `- [ ] Refactor <function-name>: <trigger type>, SDK changes: <boto3 → Azure SDK>` |
| Phase 3c | Section 11.1 (Workflow Inventory), every workflow | `- [ ] Create outputs/github-workflows/<workflow-file>: <purpose>` |
| Phase 3d | `data-migration-plan.md`, every listed store | `- [ ] Migrate <source store> to <target store> (data-migration)` |

Keep the health-endpoint, frontend, validator, and approval tasks. Never add tasks that create local `modules/*.bicep` files.
