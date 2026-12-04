# Phase 3b — Code Refactor → `@code-refactor`

**Copy-paste prompt**

```text
You are executing Phase 3b — Code Refactor for the AWS-to-Azure migration factory.

Inputs:
- Azure Region (target): <AZURE_REGION>
- outputs/azure-architecture-output/design-document.md (read Section 6, Function Rewrite Spec, in full before writing any files)
- outputs/aws-migration-artifacts/aws-inventory.json (Lambda runtimes, static site resources)
- Read-only source application: source-app/
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/azure-functions/ and, when applicable, outputs/frontend/):
- outputs/azure-functions/function_app.py
- outputs/azure-functions/requirements.txt
- outputs/azure-functions/host.json
- any supporting files the rewritten Azure Functions app needs
- outputs/frontend/ static assets, only when Section 13 or the inventory shows a static site (S3 website or CloudFront+S3)

Requirements:
1. Rewrite each Lambda handler described in Section 6 as an Azure Function (Python v2 programming model), using the trigger, authentication, SDK mapping, environment variable names, and Python version recorded in the design document.
2. Every Function App exposes an anonymous GET /api/health route that returns HTTP 200 with JSON {"status":"ok"}.
3. If there is no static site, do not create outputs/frontend/; mark the frontend task SKIPPED with the reason.
4. Run skills/sdk-migration/scripts/scan-aws-sdk.sh (or .ps1) on outputs/azure-functions/ and require exit code 0. Run local builds or tests when available.
5. Do not modify source-app/.
6. You run in parallel with Phases 3a and 3c and must not ask the user questions. If the rewrite specification is incomplete, record the open question in outputs/azure-functions/README.md and as a blocker in the task plan, mark the phase failed, and stop instead of inventing interfaces.
7. MCP failure path: if a required MCP server (microsoft-learn, aws-knowledge-mcp) is missing, unauthenticated, or throttled after retries, stop, set your Phase 3b row to BLOCKED, and record the server key and failing call under ## Blockers.
8. Update only your Phase 3b row and Phase 3b task list in outputs/migration-task-plan.md.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/azure-functions/function_app.py` | Non-empty, defines `func.FunctionApp`, and declares a `health` route (`route="health"`) with anonymous auth |
| `outputs/azure-functions/requirements.txt` | Non-empty, includes `azure-functions` plus required Azure SDK packages |
| `outputs/azure-functions/host.json` | Non-empty JSON |
| `outputs/azure-functions/` | `scan-aws-sdk.sh` or `.ps1` exits 0 (the orchestrator re-runs it) |
| `outputs/frontend/` | Present and non-empty when Phase 1 found a static site; absent otherwise (SKIPPED, not failed) |
