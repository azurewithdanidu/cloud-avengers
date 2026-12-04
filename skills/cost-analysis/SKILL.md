---
name: cost-analysis
description: 'Provide the AWS baseline estimation, egress, reservation, break-even, and ROI formulas and assumptions behind the AWS-versus-Azure cost model. Use when: estimating current AWS spend without billing data, modelling egress or reservation scenarios, or computing break-even and ROI. Does not own or write cost-comparison.md; the cost-estimator skill writes it using these formulas.'
---

# Cost Analysis Skill

## Purpose

Supply the methods and assumptions for the AWS side of the cost model and for the derived business metrics (egress, reservations, break-even, ROI). The `cost-estimator` skill owns `outputs/azure-architecture-output/cost-comparison.md` and its template and calls on this skill for every non-Azure-unit-price number.

## When to Use

- When AWS billing data is missing or incomplete and the baseline must be estimated from `aws-inventory.json`
- When egress, inter-region, or one-time data migration transfer cost must be modelled
- When reservation or savings plan scenarios need a formula and a cited savings rate
- When break-even months or 3-year ROI must be computed for `cost-comparison.md` Sections 5 to 8

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | Source workload inventory for AWS baseline estimation |
| `outputs/aws-migration-artifacts/assessment-report.md` | Traffic, scale, and risk assumptions |
| `outputs/azure-architecture-output/design-document.md` | Section 3 mapping and Section 10 cost assumptions |
| `outputs/azure-architecture-output/data-migration-plan.md` | Data volumes for one-time transfer cost |
| `source-app/doc/` | Existing billing exports, architecture notes, or runbooks |

## Outputs

None of its own. Results go into the sections of `cost-comparison.md` defined by [the cost-estimator template](../cost-estimator/references/cost-comparison-template.md): Section 3 (AWS baseline), Section 5 (reservations), Section 6 (egress), and Section 8 (break-even and ROI).

## Process

1. Look for actual cost exports or documented monthly spend in `source-app/doc/`. If present, use them as the AWS baseline and mark rows `Actual`.
2. For missing services, apply the estimation formulas in [references/cost-formulas.md](references/cost-formulas.md) and mark rows `Estimated` with the formula and inputs.
3. Model egress explicitly, including the one-time AWS egress for data migration (S3, DynamoDB export, database copy).
4. Compute reservation scenarios only for eligible services with a stable baseline; take savings rates from Retail Prices API `Reservation` rows (via `cost-estimator`), not from memory.
5. Compute break-even and 3-year ROI per scenario. If monthly savings are zero or negative, state that there is no break-even.
6. Hand the numbers to `cost-estimator`, which writes `cost-comparison.md`.

## Edge Cases / Failure Modes

- Shared AWS account costs: allocate only the migration workload share and document the allocation method.
- Bursty traffic: show at least expected and peak scenarios for Functions or event-driven costs.
- Missing network volume data: estimate from request volume and average payload size, then document the formula.
- Unsupported reservation for a service: leave it in PAYG and explain why.
- Azure architecture still changing: do not finalize numbers until the target service list in Section 3 is stable.

## Rules

- Never use placeholders such as `$X` or `TBD` in the final cost report.
- Always include egress and transfer costs.
- Always state whether a number is actual, estimated, or modeled.
- Always compute break-even explicitly when migration cost is known.
- Azure unit prices come only from `cost-estimator` (Retail Prices API); this skill never invents an Azure price.

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Pricing Calculator | https://azure.microsoft.com/en-us/pricing/calculator/ |
| Azure Retail Prices API | https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices |
| Azure Functions pricing | https://azure.microsoft.com/en-us/pricing/details/functions/ |
| Azure Blob Storage pricing | https://azure.microsoft.com/en-us/pricing/details/storage/blobs/ |
| Azure Service Bus pricing | https://azure.microsoft.com/en-us/pricing/details/service-bus/ |
| Azure Database for PostgreSQL pricing | https://azure.microsoft.com/en-us/pricing/details/postgresql/flexible-server/ |
| Azure Cosmos DB pricing | https://azure.microsoft.com/en-us/pricing/details/cosmos-db/autoscale-provisioned/ |
| Azure Front Door pricing | https://azure.microsoft.com/en-us/pricing/details/frontdoor/ |
| Azure DNS pricing | https://azure.microsoft.com/en-us/pricing/details/dns/ |
| Azure Cost Management overview | https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/overview-cost-management |
| Azure Reservations (savings vs pay-as-you-go) | https://learn.microsoft.com/en-us/azure/cost-management-billing/reservations/save-compute-costs-reservations |

### AWS Documentation

| Topic | Link |
|---|---|
| AWS Pricing Calculator | https://calculator.aws/pricing/2/home |
| AWS Lambda pricing | https://aws.amazon.com/lambda/pricing/ |
| Amazon S3 pricing | https://aws.amazon.com/s3/pricing/ |
| Amazon RDS pricing | https://aws.amazon.com/rds/pricing/ |
| Amazon DynamoDB pricing | https://aws.amazon.com/dynamodb/pricing/ |
| AWS Cost Explorer | https://aws.amazon.com/aws-cost-management/aws-cost-explorer/ |
| AWS data transfer pricing | https://aws.amazon.com/ec2/pricing/on-demand/#Data_Transfer |

### Best Practices

- **Model the network explicitly** — egress surprises destroy confidence in otherwise solid comparisons.
- **Document estimate provenance** — each line item should say whether it came from billing data, architecture evidence, or a pricing calculator assumption.
- **Show commitment options separately** — reserved pricing improves the business case only when the workload is stable enough to justify it.
- **A cost report is a decision memo, not just a table** — include recommendation, risk, and next validation step.
