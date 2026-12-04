# Mid-Migration Example

This is what a filled-in plan looks like after Phase 2 is complete and the parallel Phase 3 wave is underway. Region and account values are illustrative only; always use the values the user confirmed.

```markdown
# Migration Task Plan

Generated: 2026-07-14T00:14:16Z
Last Updated: 2026-07-14T01:06:54Z
Current Resume Point: parallel

## Migration Scope

| Field | Value |
|---|---|
| AWS Account ID | 123456789012 |
| AWS Region | us-east-1 |
| Azure Region | eastus2 |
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
| 1 — Discovery | aws-discovery | `outputs/aws-migration-artifacts/` | ✅ | 2026-07-14T00:28:04Z |
| 2 — Architecture | azure-architect | `outputs/azure-architecture-output/` | ✅ | 2026-07-14T00:54:41Z |
| 3a — IaC Transformation | iac-transformation | `outputs/bicep-templates/` | 🔄 | — |
| 3b — Code Refactor | code-refactor | `outputs/azure-functions/` | 🔄 | — |
| 3c — Pipeline Build | pipeline-builder-agent | `outputs/github-workflows/` | ✅ | 2026-07-14T01:05:12Z |
| 3d — Deployment | azure-deployer | `outputs/deployment/` | ⏳ | — |
| 4 — Validation | deployment-validation | `outputs/validation-report.md` | ⏳ | — |

## Detailed Task List

### Phase 1 — AWS Discovery
- [x] Enumerate live AWS resources in every enabled region through the `aws-mcp` server — completed 2026-07-14T00:18:50Z
- [x] Write `outputs/aws-migration-artifacts/aws-inventory.json` — completed 2026-07-14T00:21:39Z
- [x] Write `outputs/aws-migration-artifacts/dependency-graph.json` — completed 2026-07-14T00:24:18Z
- [x] Write `outputs/aws-migration-artifacts/assessment-report.md` — completed 2026-07-14T00:25:02Z
- [x] Write `outputs/aws-migration-artifacts/unmapped-resources.md` — completed 2026-07-14T00:27:44Z
- [x] Run `validate-inventory` and record exit code 0 — completed 2026-07-14T00:28:04Z

### Phase 2 — Azure Architecture
- [x] Read all artifacts in `outputs/aws-migration-artifacts/` — completed 2026-07-14T00:32:10Z
- [x] Write `outputs/azure-architecture-output/design-document.md` using `skills/architecture-design/references/design-document-template.md` (all 13 sections) — completed 2026-07-14T00:43:22Z
- [x] Write `outputs/azure-architecture-output/service-mapping.md` — completed 2026-07-14T00:46:19Z
- [x] Write `outputs/azure-architecture-output/cost-comparison.md` (cost-estimator skill) — completed 2026-07-14T00:49:10Z
- [x] Write `outputs/azure-architecture-output/architecture-diagram-azure.md` — completed 2026-07-14T00:52:51Z
- [x] Write `outputs/azure-architecture-output/data-migration-plan.md` — completed 2026-07-14T00:54:41Z

### Phase 3a — IaC Transformation
- [x] Add virtual network (AVM avm/res/network/virtual-network) to main.networking.bicep — completed 2026-07-14T00:58:37Z
- [x] Add function app (AVM avm/res/web/site) to main.compute.bicep — completed 2026-07-14T01:01:12Z
- [ ] Add storage account (AVM avm/res/storage/storage-account) to main.data.bicep
- [ ] Write `outputs/bicep-templates/parameters/<env>/<group>.bicepparam` for dev, staging, and prod
- [ ] Write `outputs/bicep-templates/bicepconfig.json`
- [ ] Run `skills/module-organization/scripts/validate-bicep.*` and record exit code 0 for every group

### Phase 3b — Code Refactor
- [ ] Refactor upload-handler: HTTP trigger, SDK changes: boto3 S3 → azure-storage-blob
- [ ] Refactor processor-handler: Service Bus trigger, SDK changes: boto3 SQS → azure-servicebus
- [ ] Add anonymous `GET /api/health` returning HTTP 200 `{"status":"ok"}`
- [x] Copy static assets to `outputs/frontend/` — SKIPPED: Phase 1 found no S3 website or CloudFront+S3 site
- [ ] Run `skills/sdk-migration/scripts/scan-aws-sdk.*` on `outputs/azure-functions/` and record exit code 0

### Phase 3c — Pipeline Build
- [x] Create outputs/github-workflows/deploy-infra.yml: per-group what-if and deploy — completed 2026-07-14T00:59:26Z
- [x] Create outputs/github-workflows/deploy-functions.yml: build and deploy the Function App — completed 2026-07-14T01:02:40Z
- [x] Configure OIDC authentication in the workflow YAML — completed 2026-07-14T01:04:18Z
- [x] Configure GitHub Environments for `dev`, `staging`, and `prod` — completed 2026-07-14T01:05:12Z

### Phase 3d — Deployment
- [ ] Run per-group what-if (no mutation) and record the summary in `outputs/deployment/deployment-log.md`
- [ ] Record human approval in `outputs/deployment/approval-record.md` (orchestrator)
- [ ] Deploy each group in dependency order
- [ ] Deploy the Function App code and confirm `GET /api/health` returns 200
- [x] Deploy `outputs/frontend/` to Azure Static Web Apps — SKIPPED: no frontend
- [ ] Migrate S3 bucket uploads to Blob container uploads (data-migration)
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
