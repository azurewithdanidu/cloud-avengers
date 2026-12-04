# Design Document Template

This file is the single heading contract for `outputs/azure-architecture-output/design-document.md`. Agents, phase gates, and validators reference this file instead of restating the headings.

## Heading Contract

The design document must contain the 13 numbered top-level headings (`## 1. Executive Summary` through `## 13. Frontend and Static Site`) exactly as written in the template below, verbatim and in order. Gates extract them with:

```bash
grep -E '^## [0-9]+\. ' skills/architecture-design/references/design-document-template.md
```

Every `###` heading in the template that has no `<placeholder>` and is not a `.n Repeat` line must also appear verbatim (the Phase 2 gate checks them), and Sections 5 and 6 need at least one `### 5.1` and `### 6.1` entry. Never omit a heading. When a section does not apply, keep the heading and write `N/A: <reason>` (Section 13 without a static site uses the exact text `No frontend`; Section 12 without stateful stores uses `No data stores to migrate`).

## Template

```markdown
# Azure Architecture Design Document

- Workload:
- AWS region(s) (input):
- Azure region (input, no default):
- Generated:
- Sources: outputs/aws-migration-artifacts/aws-inventory.json, dependency-graph.json, assessment-report.md, unmapped-resources.md

## 1. Executive Summary
- Migration scope:
- Target Azure architecture pattern:
- Primary business outcomes:
- Success criteria:
- Non-goals:

## 2. Current State
### 2.1 Workload Summary
- Business capability:
- Current AWS regions:
- Runtime model (Lambda runtimes and versions):
- Current operational pain points:

### 2.2 AWS Services and Dependencies
| AWS Service | Count / Size | Region | Dependency Notes |
|---|---|---|---|

### 2.3 Constraints and Risks
- Security and compliance constraints:
- Availability / RTO / RPO constraints:
- Data residency constraints (see skills/architecture-design/references/region-quota-residency.md):
- Unknowns requiring assumptions:

## 3. Service Mapping
### 3.1 Mapping Table
Targets come from `skills/aws-to-azure-mapping/references/service-catalogue.json` (via `lookup-service`). Summary rows only; `service-mapping.md` holds the per-resource detail and must not contradict this table.

| AWS Service | Current Configuration | Azure Equivalent | Azure SKU / Tier | Catalogue Tier (full/partial/manual) | Decision Rationale | Migration Notes |
|---|---|---|---|---|---|---|

### 3.2 Open Questions / Gaps
| AWS Resource Type | Reason (not-in-catalogue / manual / no-azure-equivalent) | Microsoft Learn source | Proposed handling |
|---|---|---|---|

### 3.3 Regional Availability and Quota Check
| Azure Service | SKU | Available in Azure region (Y/N + source) | Quota needed | Quota headroom | Blocker? |
|---|---|---|---|---|---|

### 3.4 Documented Exceptions
- API ingress exception (Functions HTTP only instead of API Management), with reason:
- Other deviations from catalogue defaults, with reason:

## 4. Target Architecture
### 4.1 Architecture Overview
- Ingress pattern (default: Azure API Management fronting Azure Functions; Consumption in dev, StandardV2 in prod):
- Compute pattern:
- Data pattern:
- Messaging pattern:
- Secret and identity pattern:

### 4.2 Mermaid Diagram Reference
- File: `outputs/azure-architecture-output/architecture-diagram-azure.md` (Mermaid block)
- Inline summary of subgraphs and flows:

### 4.3 Data Flow Narrative
1. User request path:
2. Async processing path:
3. Observability path:
4. Failure and retry path:

## 5. Bicep Module Spec
Specification only. Phase 3a writes the Bicep. Deployments are subscription-scope; each group template creates its own resource group named `rg-<workload>-<group>-<env>-<regionAbbr>` (see `skills/bicep-generation/references/naming-conventions.md`).

### 5.0 Environment Parameter Matrix
| Parameter | dev | staging | prod |
|---|---|---|---|
| apimSku | Consumption | StandardV2 | StandardV2 |

### 5.1 `<resource-name>` (group: `main.<group>.bicep`)
- Purpose:
- AVM module (`br/public:avm/res/...` or `br/public:avm/ptn/...`), no local module files:
- Group assignment (networking/security/data/monitoring/messaging/compute, or justified alternative):
- Parameters (name, type, allowed values, description):
- Resources and API versions:
- Required outputs (for cross-group `existing` lookups):
- Cross-group references and the exact naming formula to reproduce:
- Security controls (private endpoints, managed identity, RBAC):
- Environment differences:
- Dependencies:

### 5.n Repeat for every resource

## 6. Function Rewrite Spec
- Function App(s) and target path: `outputs/azure-functions/`
- Python version (GA on Azure Functions and at least the Lambda runtime; default 3.12; Flex Consumption above 3.12):
- Hosting plan:

### 6.0 Health Endpoint
Every Function App exposes an anonymous `GET /api/health` route (function name `health`, route `health`, `auth_level=ANONYMOUS`) that returns HTTP 200 with JSON body `{"status":"ok"}` and touches no downstream dependency. Smoke tests and the deployer call it.

### 6.1 `<function-name>`
- Original AWS source path (`source-app/...`):
- Azure Function trigger type:
- Entry point:
- boto3 to Azure SDK mapping (exact package names and imports):
- Environment variable mapping (old name, new name, value source: app setting or Key Vault reference):
- Auth pattern (`DefaultAzureCredential` and managed identity):
- Error handling and retry behavior:
- Required code/config files (`function_app.py`, `host.json`, `requirements.txt`):

### 6.n Repeat for every function

## 7. Security Design
- Managed identity model:
- IAM to Azure RBAC mapping (one row per assignment; see skills/azure-auth-patterns/references/iam-to-rbac.md):

| IAM Role / Policy | Azure Principal | Azure Role (built-in or custom) | Scope | Deny / Condition handling |
|---|---|---|---|---|

- Customer identity (Cognito user pools to Microsoft Entra External ID), if present:
- Key Vault secret inventory (secrets to pre-populate before deployment):
- Encryption at rest / in transit:
- WAF / ingress protection (API Management policies, Front Door WAF when used):
- Threats and mitigations:

## 8. Networking Design
- Azure region and availability zone decision:
- VNet and subnet layout:
- Private endpoints and private DNS zones:
- Public ingress path:
- Outbound egress path:
- Network policy / NSG expectations:

## 9. Monitoring Design
- Application Insights plan:
- Log Analytics workspace plan:
- Metrics and alerts:
- Distributed tracing coverage:
- Dashboard and ownership model:

## 10. Cost Estimate
- Monthly Azure pay-as-you-go estimate:
- 1-year reservation scenario:
- 3-year reservation scenario:
- One-time migration cost (including data transfer):
- Top cost drivers:
- Assumptions and sensitivity notes:
- Companion report: `outputs/azure-architecture-output/cost-comparison.md` (owned by the cost-estimator skill)

## 11. CI/CD Spec
Generated workflows are written to `outputs/github-workflows/`; users copy them into their application repository's `.github/workflows/`.

### 11.1 Workflow Inventory
| Workflow File (in outputs/github-workflows/) | Trigger | Purpose | Target Environment |
|---|---|---|---|

### 11.2 Authentication and Secrets
- OIDC / workload identity federation details (subject filter):
- RBAC needed by the GitHub principal (subscription scope):

| Secret or Variable | Value Source | Used By |
|---|---|---|
| `AZURE_CLIENT_ID` | Federated app registration or user-assigned identity | All workflows |
| `AZURE_TENANT_ID` | Microsoft Entra tenant | All workflows |
| `AZURE_SUBSCRIPTION_ID` | Target subscription | All workflows |

### 11.3 Deployment Jobs
- Infra workflow steps (one subscription-scope deployment per group, in dependency order):
- App workflow steps:
- Frontend workflow steps (only when Section 13 applies):
- Validation / smoke test steps (call `GET /api/health`):

### 11.4 Environment Promotion Model
- `dev` gate:
- `staging` gate:
- `prod` gate:

### 11.5 Deployment Order and Rollback
- Ordered deployment steps and their dependencies:
- Rollback triggers:
- Rollback actions:
- Human approval points:

## 12. Data Migration and Cutover
Detailed plan: `outputs/azure-architecture-output/data-migration-plan.md` (structure: `skills/architecture-design/references/data-migration-plan-template.md`; per-store format and procedures: `skills/data-migration/SKILL.md`). Data is copied only in Phase 3d after approval.

| Source Store | Target Store | Volume | Method (data-migration method matrix) | Sync Strategy (offline / online) | Validation (counts, checksums) | Cutover Window | Rollback Trigger and Window |
|---|---|---|---|---|---|---|---|

- DNS cutover and TTL plan:
- Write freeze or dual-write approach:
- When no stateful store exists, write `No data stores to migrate` (same text as data-migration-plan.md).

## 13. Frontend and Static Site
Applies only when the `Static site:` line under `## IaC Sources and Account Scope` in `assessment-report.md` says `yes` (S3 website hosting, or CloudFront with an S3 origin). Otherwise write `No frontend` (Phase 1 found no S3 website or CloudFront+S3 origin); Phases 3b and 3d then skip the frontend step.

- Source (S3 bucket, CloudFront distribution):
- Target: Azure Static Web Apps (SKU, region):
- Static assets copied by Phase 3b to: `outputs/frontend/`
- API base URL rewrite (API Management gateway URL):
- Custom domain and TLS:
- Deployed by: Phase 3d azure-deployer
```
