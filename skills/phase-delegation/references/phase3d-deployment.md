# Phase 3d — Deployment → `@azure-deployer` (approval-gated)

Phase 3d runs only after 3a, 3b, and 3c pass. It is delegated twice: first in `what-if` mode (no Azure mutation), then, after the orchestrator records human approval, in `deploy` mode. Only the orchestrator talks to the user; the deployer never asks for approval itself when run under `/run-migration`. See `skills/orchestration/references/approval-gates.md` for the approval record format.

## Step 3d.1: What-if (no mutation)

**Copy-paste prompt**

```text
You are executing Phase 3d — Deployment for the AWS-to-Azure migration factory, in MODE: what-if.

Inputs:
- Target environment: <ENVIRONMENT>
- Azure Subscription ID: <AZURE_SUBSCRIPTION_ID>
- Azure Region: <AZURE_REGION>
- outputs/bicep-templates/ (main.<group>.bicep, parameters/<ENVIRONMENT>/<group>.bicepparam)
- outputs/azure-functions/
- outputs/frontend/ (only if present)
- outputs/azure-architecture-output/data-migration-plan.md
- Shared task plan: outputs/migration-task-plan.md

Required output (write only under outputs/deployment/):
- outputs/deployment/what-if/ (raw run-what-if output per group)
- outputs/deployment/deployment-log.md with a "## What-if" section: per group, in deployment order, either the create, modify, and delete counts with every delete or replace listed by resource ID, or `DEFERRED` when the group depends on resources an earlier group creates.

Requirements:
1. Do not mutate Azure. Run only `az account show` and skills/what-if-validation/scripts/run-what-if.sh --output-dir outputs/deployment/what-if (PowerShell: run-what-if.ps1 -OutputDir outputs/deployment/what-if) at subscription scope with <AZURE_REGION>. It previews every main.<group>.bicep. No resource group argument is needed; templates create their resource groups.
   Deployment order: `networking`, `security`, `data`, `monitoring`, `messaging`, then any other group alphabetically, then `compute` and `compute-*` groups last. Build the list from the `main.<group>.bicep` files that exist; never from a fixed list.
   On a first deployment, groups that read resources from earlier groups report DEFERRED (ResourceGroupNotFound or ResourceNotFound). That is expected: list them as DEFERRED with the groups they depend on. Any BLOCKED line stops the phase.
2. Do not ask the user anything. If the Azure CLI is not authenticated or the subscription does not match, set your Phase 3d row to BLOCKED, record the reason under ## Blockers, and stop.
3. List the data stores from data-migration-plan.md that would be migrated, and whether outputs/frontend/ exists.
4. Keep your Phase 3d row at 🔄 and return. Do not write approval-record.md.
```

**Acceptance check:** `outputs/deployment/what-if/` holds the raw what-if output and `outputs/deployment/deployment-log.md` has a `## What-if` section covering every `main.<group>.bicep`, each with counts or `DEFERRED`, and no `BLOCKED` line. The orchestrator then presents it to the user (see approval gates) and, on explicit approval, writes `outputs/deployment/approval-record.md`.

## Step 3d.2: Deploy (after approval)

**Copy-paste prompt**

```text
You are executing Phase 3d — Deployment for the AWS-to-Azure migration factory, in MODE: deploy.

Inputs:
- Target environment: <ENVIRONMENT>
- Azure Subscription ID: <AZURE_SUBSCRIPTION_ID>
- Azure Region: <AZURE_REGION>
- Approval record: outputs/deployment/approval-record.md
- outputs/deployment/deployment-log.md (## What-if section)
- outputs/bicep-templates/, outputs/azure-functions/, outputs/frontend/ (only if present)
- outputs/azure-architecture-output/data-migration-plan.md
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/deployment/):
- outputs/deployment/deployment-log.md: append a "## Deployment" section with the deployment name, status, and outputs (including resourceGroupName) per group, the Function App host name, and a final line `Status: Succeeded` or `Status: Failed`.
- outputs/deployment/data-migration-report.md, only when data stores were migrated.

Requirements:
1. Before any mutation, read approval-record.md. Stop with BLOCKED if it is missing, or if environment, subscription, or region differ from the inputs.
2. Deployment order: `networking`, `security`, `data`, `monitoring`, `messaging`, then any other group alphabetically, then `compute` and `compute-*` groups last. Build the list from the `main.<group>.bicep` files that exist; never from a fixed list. For each group in that order, one at a time:
   a. Re-run what-if for that group only: run-what-if.sh --group <group> --no-defer --output-dir outputs/deployment/what-if (PowerShell: -Group <group> -NoDefer). Earlier groups now exist, so a missing dependency is BLOCKED.
   b. Compare with the approval: a group previewed with counts must show the same create, modify, and delete counts; a group approved as DEFERRED may only create resources (no modify, delete, or replace). Anything else stops the phase with BLOCKED "what-if changed since approval" so the orchestrator can ask again.
   c. Deploy it with `az deployment sub create --name <group>-<ENVIRONMENT>` (the generated workflows read outputs from deployments with this name). Templates create their resource groups; never ask for or create one separately.
   After the loop, every group in the approval record's infrastructure scope must show Succeeded; a group that exists on disk but is not in the approval record is BLOCKED, not skipped.
3. Deploy outputs/azure-functions/ to the Function App and confirm GET https://<host>/api/health returns HTTP 200.
4. Deploy outputs/frontend/ to Azure Static Web Apps only if it exists; otherwise record "Frontend: SKIPPED (no static site)".
5. Data migration: only when data-migration-plan.md lists stores and approval-record.md lists data migration in the allowed write scope, follow skills/data-migration/SKILL.md for each store and write data-migration-report.md with counts and checksum verification. Otherwise record "Data migration: SKIPPED" and the reason.
6. Stay inside the allowed write scope in approval-record.md. Stop on the first failure and record it; do not retry with a different tool or route.
7. Update only your Phase 3d row and Phase 3d task list in outputs/migration-task-plan.md.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/deployment/approval-record.md` | Exists, written by the orchestrator, and lists environment, subscription, region, and allowed write scope matching the run |
| `outputs/deployment/deployment-log.md` | Has `## What-if` and `## Deployment` sections; every group shows `Succeeded`; last status line is `Status: Succeeded` |
| `outputs/deployment/deployment-log.md` | Records the Function App health check as HTTP 200 |
| `outputs/deployment/deployment-log.md` | Frontend and data migration are each deployed or explicitly `SKIPPED` with a reason |
| `outputs/deployment/data-migration-report.md` | Present when `data-migration-plan.md` lists stores and approval allowed it; shows counts and verification per store |
