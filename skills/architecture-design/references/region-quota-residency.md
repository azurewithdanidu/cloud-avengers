# Regional Availability, Quotas, and Data Residency

Run these checks in Phase 2 for every Azure service and SKU in `design-document.md` Section 3, and record the result in Section 3.3. The Azure region is a required orchestrator input with no default.

## 1. Regional Availability

1. For each service and SKU, confirm it is offered in the chosen Azure region. Sources, in order: Microsoft Learn MCP `microsoft_docs_search` ("<service> region availability"), the Azure products-by-region page, then a Retail Prices API lookup (`skills/cost-estimator/scripts/fetch-prices.sh <service> <region>`); a SKU with no meter in the region is a strong signal that it is not offered there.
2. Check availability zone support when the design relies on zone redundancy.
3. Check preview status. Do not select a preview service (for example Azure HorizonDB) for production without a documented exception in Section 3.4.
4. If a service or SKU is unavailable, pick an available alternative or record a blocker in Section 3.3 and in `outputs/migration-task-plan.md`. Do not silently switch regions.

## 2. Quotas and Limits

1. List the quota-bearing resources (vCPU families for Functions Elastic Premium or App Service plans, API Management instances, Cosmos DB accounts, public IPs, Static Web Apps per subscription).
2. Compare against documented default limits (Azure subscription and service limits page). When the Azure MCP `quota` tool is available in the host, use it; it is read-only.
3. Record "Quota needed" and "Quota headroom" in Section 3.3. If headroom is unknown, say so and add a pre-deployment action for the deployer to confirm. Quota increases are requested by a human, not by an agent.

## 3. Data Residency

1. Record residency constraints from `assessment-report.md` and the user in Section 2.3.
2. Choose an Azure region in the required geography. Check where each service stores data at rest and whether any service is non-regional (for example Front Door and parts of Microsoft Entra).
3. Map AWS cross-region replication to Azure paired-region or chosen-secondary replication only when residency allows it.
4. Record any service that cannot meet the residency requirement as a blocker.

## 4. Data Migration Pointer

Data transfer, cutover, and rollback planning use `references/data-migration-plan-template.md` and the `data-migration` skill. One-time AWS egress for the transfer is costed through `cost-analysis` formulas.

## Sources

| Topic | Link |
|---|---|
| Azure products by region | https://azure.microsoft.com/en-us/explore/global-infrastructure/products-by-region/ |
| Azure regions list | https://learn.microsoft.com/en-us/azure/reliability/regions-list |
| Availability zones | https://learn.microsoft.com/en-us/azure/reliability/availability-zones-overview |
| Azure quotas overview | https://learn.microsoft.com/en-us/azure/quotas/quotas-overview |
| Azure subscription and service limits | https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/azure-subscription-service-limits |
| Data residency in Azure | https://azure.microsoft.com/en-us/explore/global-infrastructure/data-residency/ |
