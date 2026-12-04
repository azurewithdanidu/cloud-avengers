# Phase 2 — Architecture → `@azure-architect`

**Copy-paste prompt**

```text
You are executing Phase 2 — Architecture Design for the AWS-to-Azure migration factory.

Inputs:
- AWS Account ID: <AWS_ACCOUNT_ID>
- AWS Region: <AWS_REGION>
- Azure Region (target, required): <AZURE_REGION>
- outputs/aws-migration-artifacts/aws-inventory.json
- outputs/aws-migration-artifacts/dependency-graph.json
- outputs/aws-migration-artifacts/assessment-report.md
- outputs/aws-migration-artifacts/unmapped-resources.md
- Read-only source application: source-app/
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/azure-architecture-output/):
- outputs/azure-architecture-output/design-document.md
- outputs/azure-architecture-output/service-mapping.md
- outputs/azure-architecture-output/cost-comparison.md (produced with the cost-estimator skill, the single owner of this file)
- outputs/azure-architecture-output/architecture-diagram-azure.md
- outputs/azure-architecture-output/data-migration-plan.md

Requirements:
1. Read every discovery artifact before writing anything.
2. Write design-document.md with exactly the headings in skills/architecture-design/references/design-document-template.md (all 13 numbered sections). Do not rename, renumber, or drop headings.
3. Target <AZURE_REGION> for every resource. Do not hard-code another region.
4. Section 6 must specify the anonymous GET /api/health route for every Function App. In Section 13, design Azure Static Web Apps only when Phase 1 found a static site (S3 website or CloudFront+S3); otherwise state "No frontend".
5. data-migration-plan.md (consistent with Section 12) lists every data store that needs transfer, or states "No data stores to migrate".
6. MCP failure path: if a required MCP server (aws-knowledge-mcp, microsoft-learn, azure-mcp) is missing, unauthenticated, or throttled after retries, stop, set your Phase 2 row to BLOCKED, record the server key and failing call under ## Blockers, and do not write outputs that look complete.
7. Update only your Phase 2 row and Phase 2 task list in outputs/migration-task-plan.md.
8. Make the design document explicit enough that Phases 3a to 4 can proceed without rediscovery.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Contains, verbatim, all 13 `## <n>.` headings (sections 1 to 13) of `skills/architecture-design/references/design-document-template.md` and every fixed `###` heading (no `<placeholder>` or `.n Repeat` text); Sections 5 and 6 have at least one `### 5.1` and `### 6.1` entry |
| `outputs/azure-architecture-output/service-mapping.md` | Exists, non-empty, has AWS and Azure mapping columns |
| `outputs/azure-architecture-output/cost-comparison.md` | Exists, non-empty, follows the cost-estimator skill template (monthly summary table) |
| `outputs/azure-architecture-output/architecture-diagram-azure.md` | Exists, non-empty, contains a Mermaid block with at least one `subgraph` |
| `outputs/azure-architecture-output/data-migration-plan.md` | Exists, lists stores or states none |
