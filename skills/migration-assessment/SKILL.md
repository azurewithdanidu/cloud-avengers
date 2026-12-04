---
name: migration-assessment
description: 'Score each discovered AWS service for migration complexity, flag risks and data stores that need data migration, route unmapped resources to the manual-migration checklist, and write outputs/aws-migration-artifacts/assessment-report.md. Use when: aws-inventory.json exists and Phase 1 needs its assessment report, when re-scoring complexity, or when checking which resources need a manual or data-migration path. DO NOT USE FOR: enumerating live AWS resources or writing aws-inventory.json (use aws-inventory-scan).'
---


# Migration Assessment Skill

## Purpose

Produce a risk-annotated migration assessment report so the azure-architect agent can make informed design decisions and the project manager can sequence work correctly.

## When to Use

After `aws-inventory-scan` has written a valid `aws-inventory.json` and `dependency-graph.json`. Never run it on a blocked or partial inventory.

## Process

1. Read `outputs/aws-migration-artifacts/aws-inventory.json` and `dependency-graph.json`.
2. For each service, assign a complexity score using [complexity-scoring.md](references/complexity-scoring.md). Every entry in `unmapped_resources` is High.
3. Flag risk factors using the [risk-flag catalogue](references/risk-flag-catalogue.md), including multi-region, AWS Organizations membership, and non-CloudFormation IaC sources.
4. Build the Data Migration Register: for each resource, run `skills/aws-to-azure-mapping/scripts/lookup-service.sh <resource_type>` (or `.ps1 -ResourceType`) and list it when `data_migration` is not `none`. When the catalogue is not installed, use the store list in the report template.
5. Sequence migration phases using `dependency-graph.json`.
6. Write `outputs/aws-migration-artifacts/assessment-report.md` using [assessment-report-template.md](references/assessment-report-template.md), including the current-state Mermaid diagram.
7. Optionally run `scripts/score-complexity.sh` (or `.ps1`) as a cross-check; every `UNMAPPED:` line it prints must match a row in `unmapped-resources.md`.

---


## Reference Files

| File | Load when |
|---|---|
| [references/complexity-scoring.md](references/complexity-scoring.md) | Scoring effort per service (Lambda, RDS, EKS/ECS, S3, EventBridge/SQS/SNS) and computing the composite LOW/MEDIUM/HIGH/CRITICAL rating |
| [references/risk-flag-catalogue.md](references/risk-flag-catalogue.md) | Flagging known high-risk migration patterns (Lambda layers, DynamoDB Streams, custom VPC, etc.) |
| [references/resource-documentation-template.md](references/resource-documentation-template.md) | Per-resource documentation block used inside `assessment-report.md` |
| [references/assessment-report-template.md](references/assessment-report-template.md) | Full `assessment-report.md` structure (Executive Summary, Service Complexity Matrix, Data Migration Register, Risk Register, etc.) |
| [references/manual-migration-checklist.md](references/manual-migration-checklist.md) | Routing every unmapped or `manual`-tier resource, non-CloudFormation IaC source, and AWS Organizations estate |

## Rules

- **Never assign Low complexity to any Lambda function** — all Lambda → Functions conversions require at minimum Medium due to handler signature changes.
- **Never omit services from the matrix** — every service in `aws-inventory.json` must appear in the Service Complexity Matrix.
- **Always include a phase sequencing recommendation** — dependencies must come before the services that depend on them.
- **Flag any service with no clear Azure equivalent** as High complexity with a note in "Open Questions / Gaps".
- Never drop an unmapped resource: it appears in the matrix, the Risk Register, and `unmapped-resources.md`, routed to the manual-migration checklist.
- Always flag data stores: every store with data gets a Data Migration Register row; write "No data stores to migrate" only when there are none.
- API Gateway maps to Azure API Management fronting Azure Functions by default.
- **Effort estimates must match the scoring tables** — do not invent numbers.

## Scripts

| Script | When to run |
|---|---|
| `./scripts/score-complexity.sh` | Run on Bash/macOS/Linux/WSL after `aws-inventory.json` exists to print a quick complexity summary; it prefers the `Service Complexity Matrix` in `assessment-report.md` when present. Exit 0 summary, 1 bad input, 2 usage error. |
| `./scripts/score-complexity.ps1` | Run the same reporting flow on PowerShell 7+ environments, including Windows developer workstations and CI runners. |

## Output

- `outputs/aws-migration-artifacts/assessment-report.md` — non-empty, contains all required sections

---

## References

### AWS Documentation

| Topic | Link |
|---|---|
| AWS Migration Hub | https://docs.aws.amazon.com/migrationhub/latest/ug/whatishub.html |
| AWS Application Discovery Service | https://docs.aws.amazon.com/application-discovery/latest/userguide/what-is-appdiscovery.html |
| AWS Well-Architected Framework | https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html |
| AWS Lambda pricing | https://aws.amazon.com/lambda/pricing/ |
| Amazon RDS pricing | https://aws.amazon.com/rds/pricing/ |
| Amazon EKS pricing | https://aws.amazon.com/eks/pricing/ |
| Amazon S3 pricing | https://aws.amazon.com/s3/pricing/ |

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Migrate overview | https://learn.microsoft.com/en-us/azure/migrate/migrate-services-overview |
| Azure Well-Architected Framework | https://learn.microsoft.com/en-us/azure/well-architected/ |
| Compute comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/compute |
| Database comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/databases |
| Messaging comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/messaging |
| Networking comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/networking |
| Storage comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/storage |
| Security and identity comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/security-identity |
| Accounts and organizations comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/accounts |
| Azure architecture center — migration | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/ |

### Best Practices

- **Use AWS Migration Hub** to import discovery data and track migration status across tools.
- **Dependency mapping is mandatory** before scoring complexity — an apparently simple Lambda may depend on 10 services.
- **Always document IAM Permission Boundaries and custom VPC configurations** separately — they are the highest-risk migration blockers.
- **DynamoDB Streams → Cosmos DB Change Feed** is not a 1:1 migration — always flag this as HIGH complexity.
