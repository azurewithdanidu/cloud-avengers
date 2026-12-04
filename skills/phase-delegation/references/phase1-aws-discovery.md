# Phase 1 — AWS Discovery → `@aws-discovery`

**Copy-paste prompt**

```text
You are executing Phase 1 — AWS Discovery for the AWS-to-Azure migration factory.

Inputs:
- AWS Account ID: <AWS_ACCOUNT_ID>
- AWS Region (primary, context only): <AWS_REGION>
- Azure Region (target): <AZURE_REGION>
- Read-only source application (optional context): source-app/
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/aws-migration-artifacts/):
- outputs/aws-migration-artifacts/aws-inventory.json
- outputs/aws-migration-artifacts/dependency-graph.json
- outputs/aws-migration-artifacts/assessment-report.md
- outputs/aws-migration-artifacts/unmapped-resources.md

Requirements:
1. Enumerate live resources through the `aws-mcp` server (read-only) in every enabled region; the primary region is context, not a filter. Do not run the AWS CLI directly.
2. MCP failure path: if `aws-mcp` is missing, unauthenticated, or throttled after retries, or enumeration is incomplete, stop. Do not write aws-inventory.json or any other required output, and do not substitute source-app/ for live discovery. Set your Phase 1 row to BLOCKED in outputs/migration-task-plan.md and record the server key, the failing call, and the affected regions or services under ## Blockers.
3. Otherwise write all four outputs. Migration risks belong in assessment-report.md, not in Blockers. List every resource type that is unknown to the service catalogue or tiered `manual` in unmapped-resources.md; never drop one.
4. Update only your Phase 1 row and Phase 1 task list in outputs/migration-task-plan.md.
5. Run skills/aws-inventory-scan/scripts/validate-inventory.sh (or .ps1) on the inventory and require exit code 0 before reporting success.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | `validate-inventory.sh` or `.ps1` exits 0 |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Exists, non-empty, valid JSON |
| `outputs/aws-migration-artifacts/assessment-report.md` | Exists, non-empty, has at least one `##` heading plus findings, and a `Discovery principal:` line. When it says `read_only_verified: false`, show that line and its reason to the user before starting Phase 2 |
| `outputs/aws-migration-artifacts/unmapped-resources.md` | Exists (it may state that no resources are unmapped) |
| Phase 1 row | Not `BLOCKED`; a `BLOCKED` row fails the phase even if files exist |
