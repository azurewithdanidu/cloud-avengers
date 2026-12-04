# Phase 4 — Validation → `@deployment-validation`

**Copy-paste prompt**

```text
You are executing Phase 4 — Validation for the AWS-to-Azure migration factory.

Inputs:
- Target environment: <ENVIRONMENT>
- Azure Subscription ID: <AZURE_SUBSCRIPTION_ID>
- Azure Region: <AZURE_REGION>
- outputs/azure-architecture-output/design-document.md
- outputs/azure-architecture-output/architecture-diagram-azure.md
- outputs/bicep-templates/
- outputs/azure-functions/
- outputs/github-workflows/
- outputs/deployment/deployment-log.md (deployment names, resource groups, Function App host)
- Approved write scope: outputs/deployment/approval-record.md
- Shared task plan: outputs/migration-task-plan.md

Required outputs:
- outputs/validation-report.md (the report)
- outputs/deployment-validation/ (evidence only: raw smoke-test and security-script output, one file per check)

Requirements:
1. Validate the deployed solution against the architecture, security, networking, monitoring, and CI/CD specifications in the design document, using the resource groups recorded in deployment-log.md.
2. Smoke tests call GET https://<host>/api/health and require HTTP 200. Save raw output from skills/smoke-testing/scripts/smoke-test.* and skills/azure-security-patterns/scripts/verify-security.* under outputs/deployment-validation/ and write nothing else outside outputs/validation-report.md.
3. Run data-changing smoke tests (write and read back) only for data stores listed under Phase 4 in the allowed write scope of approval-record.md. If none are listed, run read-only checks and mark the end-to-end data test SKIPPED, not PASSED.
4. Never redeploy, change configuration, or assign roles. Report what must be fixed; the orchestrator decides on redeploy after fresh approval.
5. The first line of outputs/validation-report.md must be exactly `## Status: PASSED` or `## Status: FAILED`. Any failed critical check means FAILED.
6. MCP failure path: if a required MCP server (microsoft-learn, azure-mcp) is missing, unauthenticated, or throttled after retries, stop, set your Phase 4 row to BLOCKED, and record the server key and failing call under ## Blockers.
7. If prerequisite artifacts are missing, mark the phase failed and name the missing prerequisite.
8. Update only your Phase 4 row and Phase 4 task list in outputs/migration-task-plan.md.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/validation-report.md` | First line (`head -n 1`) is exactly `## Status: PASSED` or `## Status: FAILED` |
| `outputs/validation-report.md` | Summarizes checks performed, marks unapproved data tests SKIPPED, and gives remediation notes for failures, citing evidence files |
| `outputs/deployment-validation/` | Contains the raw smoke-test and security-script output referenced by the report |
