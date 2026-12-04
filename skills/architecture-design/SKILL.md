---
name: architecture-design
description: 'Design the Azure target architecture from AWS discovery artifacts and write the Phase 2 design artifacts. Use when: creating or repairing outputs/azure-architecture-output/design-document.md, service-mapping.md, or data-migration-plan.md, choosing Azure services and SKUs, checking regional availability, quotas, or data residency, or documenting WAF tradeoffs.'
---

# Architecture Design Skill

## Purpose

Convert AWS discovery evidence into a complete Azure target design that downstream IaC, code-refactor, pipeline, deployment, and validation phases can implement without ambiguity.

## When to Use

- During Phase 2, immediately after discovery artifacts are ready
- Before any Bicep, Azure Functions, workflow, or validation work starts
- When a resume run needs to rebuild or repair `design-document.md`
- When Azure service selection, SKU choice, region availability, or WAF tradeoffs need to be documented

## Inputs

| Path | Role |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | AWS resource inventory and configuration baseline |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Upstream and downstream dependency evidence |
| `outputs/aws-migration-artifacts/assessment-report.md` | Complexity matrix, risk register, constraints, `## Current-State Architecture` diagram, `## Data Migration Register`, and the `Static site:` line under `## IaC Sources and Account Scope` |
| `outputs/aws-migration-artifacts/unmapped-resources.md` | Manual and unknown types; each goes to Section 3.2 |
| Azure region and AWS region(s) | Required orchestrator inputs; no defaults |
| `source-app/` | Read-only application code and documentation |

## Outputs

| Path | Template |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | [references/design-document-template.md](references/design-document-template.md) (single heading contract) |
| `outputs/azure-architecture-output/service-mapping.md` | [references/service-mapping-template.md](references/service-mapping-template.md) |
| `outputs/azure-architecture-output/data-migration-plan.md` | [references/data-migration-plan-template.md](references/data-migration-plan-template.md) |
| `outputs/azure-architecture-output/architecture-diagram-azure.md` | `architecture-diagramming` skill |
| `outputs/azure-architecture-output/cost-comparison.md` | `cost-estimator` skill (owner of the cost template) |

## Process

### 1. Build the design from evidence, not memory

1. Read all Phase 1 artifacts first.
2. Map every resource type with the `aws-to-azure-mapping` skill (`lookup-service` against `service-catalogue.json`). Read the category skill named by `owner_skill` (for example `rds-to-azure-databases`, `eventing-and-messaging`, `networking-migration`, `containers-to-aca-aks`, `step-functions-to-durable-functions`).
3. Confirm current Azure guidance with Microsoft Learn MCP (`microsoft_docs_search`, `microsoft_docs_fetch`) and `azure-mcp/get_azure_bestpractices`. Cite sources.
4. Record the reason for each decision, its primary WAF pillar, and any tradeoff ([references/waf-decision-tables.md](references/waf-decision-tables.md), [references/service-specific-design-rules.md](references/service-specific-design-rules.md)).

### 2. Mandatory design decisions

- API ingress: AWS API Gateway maps to Azure API Management fronting Azure Functions (`Consumption` dev, `StandardV2` prod). Functions HTTP only is a documented exception in Section 3.4.
- Health endpoint: Section 6.0 specifies anonymous `GET /api/health` returning HTTP 200 `{"status":"ok"}` for every Function App.
- Frontend: design Azure Static Web Apps in Section 13 only when the `Static site:` line in `assessment-report.md` says `yes` (S3 website, or CloudFront with an S3 origin). Otherwise Section 13 says `No frontend`.
- Identity: map IAM with `skills/azure-auth-patterns/references/iam-to-rbac.md` into Section 7.
- Region, quotas, residency: run [references/region-quota-residency.md](references/region-quota-residency.md) for every service and SKU and fill Section 3.3. An unavailable service or SKU is a blocker, not a silent region change.
- Data: every store in the assessment's `## Data Migration Register` (and any stateful store in the inventory) gets a row in `data-migration-plan.md` and Section 12, or both say `No data stores to migrate`. Execution belongs to the `data-migration` skill in Phase 3d after approval.
- Unknown or manual types: list them in Section 3.2 and route them to the manual-migration checklist; never drop them.

### 3. Write the artifacts in order

1. `design-document.md`, with the headings in the template verbatim.
2. `service-mapping.md`, consistent with Section 3.
3. `data-migration-plan.md`, consistent with Section 12.
4. `architecture-diagram-azure.md`, matching Sections 4, 7, and 8.
5. `cost-comparison.md` via `cost-estimator`, matching Section 10.

### 4. Edge Cases / Failure Modes

- Unknown traffic profile: provide low, expected, and peak assumptions and call out the uncertainty in Section 10.
- No direct service mapping: document the bridge pattern or redesign instead of forcing a one-to-one mapping.
- Conflicting RTO/RPO and budget: follow the documented business requirement and surface the cost tradeoff.
- Multi-region pressure without evidence: default to single region plus zone redundancy.
- Preview service is the only match: record a Section 3.4 exception and a risk.

## Rules

- **Serverless-first:** prefer Azure Functions unless the source workload proves a different compute model is required.
- **Single-region by default:** multi-region is opt-in, not assumed.
- **Design document before build artifacts:** Bicep, workflow, and code generation depend on it. Phase 2 specifies Bicep in Section 5 but never writes `.bicep` files.
- **Cite the evidence source:** each major choice should trace back to a discovery artifact, a skill, or current Azure documentation.
- **Do not invent AWS facts:** if a value is missing, state the assumption and mark it in the cost and risk sections.

## Best Practices

- Keep Section 5 granular enough that each Bicep module has one clear responsibility.
- Keep Section 6 concrete enough that a refactor agent can translate code without rediscovering triggers or SDKs.
- Mirror Section 4 and the Mermaid file so diagram and prose never diverge.
- Capture both the default decision and the reason not to choose the obvious alternative when the tradeoff matters.
- Write the CI/CD section as implementation guidance, not a conceptual summary.

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Well-Architected Framework | https://learn.microsoft.com/en-us/azure/well-architected/ |
| WAF Reliability pillar | https://learn.microsoft.com/en-us/azure/well-architected/reliability/ |
| WAF Security pillar | https://learn.microsoft.com/en-us/azure/well-architected/security/ |
| WAF Cost Optimization pillar | https://learn.microsoft.com/en-us/azure/well-architected/cost-optimization/ |
| WAF Operational Excellence pillar | https://learn.microsoft.com/en-us/azure/well-architected/operational-excellence/ |
| WAF Performance Efficiency pillar | https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/ |
| Azure Architecture Center | https://learn.microsoft.com/en-us/azure/architecture/ |
| Cloud design patterns | https://learn.microsoft.com/en-us/azure/architecture/patterns/ |
| Azure for AWS professionals | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/ |
| Azure Functions hosting options | https://learn.microsoft.com/en-us/azure/azure-functions/functions-scale |
| Azure Container Apps vs AKS decision guide | https://learn.microsoft.com/en-us/azure/container-apps/compare-options |
| Azure products by region | https://azure.microsoft.com/en-us/explore/global-infrastructure/products-by-region/ |
| Azure quotas overview | https://learn.microsoft.com/en-us/azure/quotas/quotas-overview |
| Azure API Management v2 tiers | https://learn.microsoft.com/en-us/azure/api-management/v2-service-tiers-overview |
| Azure Static Web Apps overview | https://learn.microsoft.com/en-us/azure/static-web-apps/overview |
| Migrate databases from AWS | https://learn.microsoft.com/en-us/azure/migration/migrate-databases-from-aws |
| Azure availability zones | https://learn.microsoft.com/en-us/azure/reliability/availability-zones-overview |
| Azure Front Door documentation | https://learn.microsoft.com/en-us/azure/frontdoor/front-door-overview |
| Azure Key Vault best practices | https://learn.microsoft.com/en-us/azure/key-vault/general/best-practices |

### AWS Documentation

| Topic | Link |
|---|---|
| AWS Well-Architected Framework | https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html |
| AWS Architecture Center | https://aws.amazon.com/architecture/ |
| AWS Migration whitepaper | https://docs.aws.amazon.com/whitepapers/latest/aws-migration-whitepaper/welcome.html |

### Best Practices

- **Security is a gating pillar, not a tie-breaker** — reject architectures that require long-lived secrets or uncontrolled public exposure.
- **Document module and function contracts explicitly** — they are the backbone of downstream automation.
- **State assumptions where facts are missing** — hidden assumptions become failed deployments later.
- **Keep service mapping, architecture narrative, and cost model aligned** — mismatches between the three cause cascading Phase 3 failures.
