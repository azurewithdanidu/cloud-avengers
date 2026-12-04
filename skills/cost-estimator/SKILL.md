---
name: cost-estimator
description: 'Own outputs/azure-architecture-output/cost-comparison.md and its template, filling every Azure cost from live Azure Retail Prices API data (no auth) per SKU and region. Use when: writing or refreshing cost-comparison.md in Phase 2, looking up a current Azure unit price, or pricing pay-as-you-go versus reservation scenarios. DO NOT USE FOR: estimating the AWS baseline or egress, or modelling reservation break-even and ROI formulas (use cost-analysis, which this skill consumes).'
---

# Cost Estimator Skill

## Purpose

Write `outputs/azure-architecture-output/cost-comparison.md`, the single cost artifact of Phase 2. Every Azure number must trace back to an API-returned `retailPrice`. AWS baseline, egress, reservation, break-even, and ROI numbers use the formulas in the `cost-analysis` skill.

## When to Use

- After `design-document.md` Section 3 lists the target Azure services and SKUs
- When writing or refreshing `outputs/azure-architecture-output/cost-comparison.md`
- When any Azure unit price must be API-verified
- When a stakeholder asks for pay-as-you-go versus reservation cost scenarios

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section 3 and Section 10 define target services, SKUs, and usage assumptions |
| Azure region (orchestrator input) | Required `armRegionName`; there is no default region |
| `outputs/aws-migration-artifacts/assessment-report.md` | Traffic and scale assumptions used to derive request and hour counts |
| `skills/cost-analysis/references/cost-formulas.md` | AWS baseline, egress, reservation, break-even, and ROI formulas |

## Process

1. Read `design-document.md` Sections 3 and 10 for the Azure services, SKUs, and usage assumptions.
2. For each service, fetch live prices with `scripts/fetch-prices.sh` (or `.ps1`), Azure MCP `pricing`, or the Universal Discovery Workflow below.
3. Apply the free-tier and tiered-pricing rules.
4. Fetch `Reservation` rows for eligible services.
5. Get AWS baseline, egress, break-even, and ROI numbers using the `cost-analysis` formulas.
6. Write `cost-comparison.md` using [references/cost-comparison-template.md](references/cost-comparison-template.md), the only template for this file.

---
## Azure Retail Prices API

**Base URL:** `https://prices.azure.com/api/retail/prices`  
**Auth:** None required.  
**Method:** HTTP GET with OData `$filter` query parameter.  
**Response schema:**

```json
{
  "BillingCurrency": "USD",
  "Items": [
    {
      "retailPrice": 0.182,
      "unitPrice": 0.182,
      "unitOfMeasure": "1 Hour",
      "currencyCode": "USD",
      "skuName": "Premium",
      "productName": "Premium Functions",
      "meterName": "Premium vCPU Duration",
      "serviceName": "Functions",
      "serviceFamily": "Compute",
      "armRegionName": "australiaeast",
      "type": "Consumption"
    }
  ],
  "NextPageLink": null,
  "Count": 2
}
```

**OData filter fields available:**

| Field | Description | Example value |
|---|---|---|
| `armRegionName` | Azure region ARM name | `australiaeast`, `eastus`, `westeurope` |
| `serviceName` | Top-level service name | `Functions`, `Storage`, `SQL Database` |
| `serviceFamily` | Broad category | `Compute`, `Storage`, `Networking`, `Databases` |
| `productName` | Specific product within a service | `Premium Functions`, `Blob Storage` |
| `skuName` | Tier or redundancy variant | `EP1`, `Hot LRS`, `General Purpose` |
| `meterName` | Individual billing dimension | `Premium vCPU Duration`, `Hot LRS Data Stored` |
| `priceType` | Pricing model | `Consumption`, `Reservation`, `DevTest` |
| `currencyCode` | Currency | `USD` |
| `type` | Alias for priceType | `Consumption` |

---

## Universal Discovery Workflow

Use this process for **every service** in the target architecture, regardless of service type.

### Step 1 — Discover available product names

Start broad. If you don't know the exact `productName`, query by `serviceName` or a `contains()` substring match:

```
GET https://prices.azure.com/api/retail/prices?$filter=armRegionName eq '<region>' and serviceName eq '<service>'
```

Or by substring when the service name is uncertain:

```
GET https://prices.azure.com/api/retail/prices?$filter=armRegionName eq '<region>' and contains(productName,'<keyword>')
```

Scan the returned `Items` to identify the correct `productName`, `skuName`, and `meterName` values for the tier you are costing.

> **If `Count` is 0:** The service may be global (no per-region meter), or the product name differs from the portal display name. Drop `armRegionName` and add `currencyCode eq 'USD'` instead, then re-query.

### Step 2 — Narrow to the exact meter

Refine the filter to `productName eq '<exact value>'` and check all returned `meterName` values. A single product typically has multiple meters (e.g., vCPU hours, memory hours, data stored, read ops, write ops). Identify every meter that applies to the workload.

```
GET https://prices.azure.com/api/retail/prices?$filter=armRegionName eq '<region>' and productName eq '<exact product name>' and priceType eq 'Consumption'
```

### Step 3 — Extract and calculate

For each relevant meter:
1. Read `retailPrice` and `unitOfMeasure` from the response.
2. Estimate monthly units from workload assumptions (hours, GB, operations, etc.).
3. Multiply: `retailPrice × estimated_units = monthly_cost`.
4. Tag the row `API ✓` in the output table.

### Step 4 — Handle pagination

If `NextPageLink` is not null, follow it to retrieve additional pages before selecting the correct meter.

### Step 5 — Handle services with no regional meter

Some services (Static Web Apps, Private Link, Azure DNS, Front Door, CDN) are globally priced. Drop `armRegionName` and filter by `currencyCode eq 'USD'` only. Note this in the Assumptions section of the output.

---


## Service Catalog — Filter Reference

See [references/service-catalog-filters.md](references/service-catalog-filters.md) for starting `$filter` queries grouped by category (Compute, Storage, Databases, Networking, AI/ML, Integration & Messaging, Security & Identity, Management & Monitoring, Developer Tools & DevOps). Use it as a starting point, then refine per Step 2 above — service names and SKUs change over time.

## Handling Free Tiers and Tiered Pricing

Many services have free tiers or volume tiers. The API returns multiple `Items` for the same `meterName` with different `tierMinimumUnits`:

```json
[
  { "tierMinimumUnits": 0,       "retailPrice": 0.00,  "meterName": "Analytics Logs Data Ingestion" },
  { "tierMinimumUnits": 5,       "retailPrice": 3.34,  "meterName": "Analytics Logs Data Ingestion" }
]
```

**Rule:** Select the tier whose `tierMinimumUnits` is ≤ your estimated monthly consumption. For workloads that span multiple tiers, calculate the cost in each tier bracket and sum them.

---

## Reserved Instance / Savings Plan Pricing

To fetch Reserved pricing (1-year or 3-year) instead of pay-as-you-go:

```
GET https://prices.azure.com/api/retail/prices?$filter=<your filter> and priceType eq 'Reservation'
```

Include both Consumption and Reservation rows in the output table when the service supports reservations, so stakeholders can see the savings opportunity.

---

## Services That Are Free

The following services have **no billable meter** in the API. Record them as `$0.00 — Free` in the output table:

- **Azure Virtual Network (VNet)** — creation, maintenance, subnets, NSGs
- **Azure Resource Manager** — API calls, deployments, resource groups
- **Azure Managed Identity** — system-assigned and user-assigned
- **Azure RBAC** — role assignments
- **Azure Policy** — policy definitions and compliance scanning
- **Microsoft Entra ID Free** — basic identity directory

---

## Outputs

| Path | Result |
|---|---|
| `outputs/azure-architecture-output/cost-comparison.md` | Written from [references/cost-comparison-template.md](references/cost-comparison-template.md) with SKU-level Azure prices, AWS baseline, reservations, egress, break-even, ROI, and assumptions. Adapt rows to the services in the target architecture. |

## Rules

1. **Never invent a price.** If the API returns `Count: 0`, broaden the filter and document the fallback query used.
2. **Always tag each row** with `API ✓` (price confirmed from API response) or `Estimated` (reasonable industry assumption with rationale).
3. **Always record the query used** in an Assumptions section or code comment so future runs can re-fetch the same data.
4. **Re-fetch before each output generation** — retail prices change. Stale embedded prices must not be copy-pasted from previous runs.
5. **Show subtotals** for multi-meter services (e.g., Functions has both vCPU and memory meters).
6. **If `NextPageLink` is non-null**, follow it to retrieve all pages before selecting the correct meter.
7. **Match on `meterName`**, not just `skuName` — multiple meters share the same `skuName` (e.g., "Premium" has both vCPU and Memory meters).
8. **Use `retailPrice`**, not `unitPrice` — they are usually identical for Consumption pricing but `retailPrice` is the public list price.

---

## Scripts

These are read-only lookups (no Azure resources are changed), so agents may run them.

| Script | When to run |
|---|---|
| `./scripts/fetch-prices.sh <SERVICE_NAME> <ARM_REGION> [SKU_NAME]` | Bash (macOS, Linux, WSL; needs `curl` and `jq`). Live Retail Prices API lookup for a service and region, with an optional SKU substring. Exit 0 with a price table, exit 1 on usage error, API failure, or no rows. |
| `./scripts/fetch-prices.ps1 -ServiceName <name> -ArmRegion <region> [-SkuName <sku>]` | Same lookup on PowerShell 7+. |

Runtime order: Bash, then `pwsh`. If neither runtime nor network access is available, use Azure MCP `pricing` or the `web` tool against the same API, and record the query in Section 10 of the report.

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Retail Prices API reference | https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices |
| Azure Retail Prices API — interactive explorer | https://prices.azure.com/api/retail/prices |
| Azure Cost Management documentation | https://learn.microsoft.com/en-us/azure/cost-management-billing/ |
| Azure Pricing Calculator | https://azure.microsoft.com/en-us/pricing/calculator/ |
| Azure Savings Plans | https://learn.microsoft.com/en-us/azure/cost-management-billing/savings-plan/savings-plan-compute-overview |
| Azure Reservations overview | https://learn.microsoft.com/en-us/azure/cost-management-billing/reservations/save-compute-costs-reservations |
| Azure Free tier services | https://azure.microsoft.com/en-us/pricing/free-services/ |
| Azure consumption APIs | https://learn.microsoft.com/en-us/azure/cost-management-billing/automate/consumption-api-overview |
| OData filter query syntax | https://learn.microsoft.com/en-us/azure/search/search-query-odata-filter |

### Best Practices

- **Always re-fetch prices at generation time** — the Retail Prices API is unauthenticated and fast. Embedded prices from previous runs become stale within weeks.
- **Tiered pricing requires per-bracket calculation:** Many Azure meters have `tierMinimumUnits` — always check for all tiers before assuming a flat rate.
- **`Count: 0` is a signal, not an error** — it means the filter is too narrow. Drop fields one at a time (`armRegionName`, then `skuName`) until you find the right meter. Document the fallback query in Assumptions.
- **Reservation pricing is always worth showing** for services with predictable baseline usage — 1-year reserved VMs and databases typically cost 30–40% less than pay-as-you-go.
- **AWS Cost Explorer exports** are the most accurate source of historical AWS spend — request them from the customer before estimating AWS baseline costs.

---

## Updating `cost-comparison.md`

1. Re-fetch every price at generation time with the script, Azure MCP `pricing`, or the `web` tool.
2. Extract `retailPrice` for the exact `meterName` and multiply by the usage estimate.
3. Fill the template sections, tagging each row `API ✓` or `Estimated`.
4. Record the retrieval date, Azure region, and every query in the document.
5. Update the Phase 2 row in `outputs/migration-task-plan.md` through the `task-tracking` skill.
