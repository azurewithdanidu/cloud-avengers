# cost-comparison.md Template

This is the only template for `outputs/azure-architecture-output/cost-comparison.md`. The `cost-estimator` skill owns the file and this template. The `cost-analysis` skill supplies the AWS baseline, egress, reservation, break-even, and ROI formulas in [../../cost-analysis/references/cost-formulas.md](../../cost-analysis/references/cost-formulas.md); cite the formula used in each section.

Adapt the rows to the services in `design-document.md` Section 3. Do not hard-code a fixed service list. Replace every `<...>` value; the final file must not contain `<...>`, `$X`, or `TBD`.

```markdown
# Cost Comparison: AWS vs Azure

> Azure prices fetched from the Azure Retail Prices API (https://prices.azure.com/api/retail/prices)
> with `skills/cost-estimator/scripts/fetch-prices.{sh,ps1}` or Azure MCP `pricing`.
> Retrieved: <ISO date>. Currency: USD. Azure region: <armRegionName>. AWS region(s): <regions>.

## 1. Executive Summary
- Current AWS monthly cost: <amount> (<actual | estimated | modeled>)
- Projected Azure monthly cost (pay-as-you-go): <amount>
- Monthly delta: <amount>
- One-time migration cost: <amount or "not provided">
- Break-even: <months, or "no break-even under the modeled scenario">

## 2. Scope and Inputs
- Discovery artifacts used:
- Source billing exports or documentation used:
- Target Azure services modeled (from design-document.md Section 3):
- Workload assumptions (requests, GB stored, GB egress, hours):

## 3. AWS Current Monthly Cost Baseline
| Service Category | AWS Service | Quantity / Usage | Monthly Cost (USD) | Source (Actual / Estimated + formula) |
|---|---|---|---:|---|

## 4. Azure SKU-Level Price Detail (Pay-as-you-go)
| Azure Service | SKU / Meter | `retailPrice` | Unit | Est. Units/Month | Est. Monthly (USD) | Source |
|---|---|---:|---|---:|---:|---|
| <service> | <meterName> | <retailPrice> | <unitOfMeasure> | <units> | <amount> | API ✓ |
| <service> subtotal | | | | | <amount> | |
| Azure total | | | | | <amount> | |

## 5. Reservation and Commitment Scenarios
| Scenario | Eligible Services | Monthly Cost (USD) | Savings vs PAYG | Source / Notes |
|---|---|---:|---:|---|
| Pay-as-you-go | | | | |
| 1-year reservation or savings plan | | | | `priceType eq 'Reservation'` query |
| 3-year reservation or savings plan | | | | `priceType eq 'Reservation'` query |

## 6. Network and Data Egress
- AWS egress formula and result:
- Azure egress formula and result:
- Front Door, CDN, or API Management data contribution:
- Inter-region transfer assumptions:
- One-time data migration transfer (AWS egress for S3, DynamoDB, RDS copy):

## 7. Monthly Cost Summary
| Category | AWS | Azure PAYG | Azure 1yr | Azure 3yr | Delta vs AWS (PAYG) |
|---|---:|---:|---:|---:|---:|
| Compute | | | | | |
| Storage | | | | | |
| Databases | | | | | |
| Networking and ingress | | | | | |
| Messaging | | | | | |
| Monitoring | | | | | |
| Security and identity | | | | | |
| Total | | | | | |

## 8. Annual Projection, Break-even, and ROI
| Metric | AWS | Azure PAYG | Azure 1yr | Azure 3yr |
|---|---:|---:|---:|---:|
| Monthly run-rate | | | | |
| Annual run-rate | | | | |
| Break-even (months) | | | | |
| 3-year ROI | | | | |

## 9. Cost Optimisation Levers
| Change | Approx. Saving per Month | Trade-off |
|---|---:|---|

## 10. Assumptions and Price Queries
- The exact filter or script command used for each Azure service.
- Estimated monthly units for each meter.
- Queries that returned `Count: 0` and the fallback used.
- Free-tier boundaries applied (`tierMinimumUnits`).
- Free services recorded as $0.00 (VNet, Managed Identity, RBAC, Azure Policy).
- Excluded costs (support plans, shared landing zone, labour).

## 11. Sensitivity and Risk Notes
- Traffic growth sensitivity (at least plus or minus 15% where usage is estimated):
- Reservation commitment risk:
- Services with the highest estimate uncertainty:

## 12. Recommendation
- Recommended Azure pricing posture:
- Conditions that would change the decision:
- Next pricing validation step:
```
