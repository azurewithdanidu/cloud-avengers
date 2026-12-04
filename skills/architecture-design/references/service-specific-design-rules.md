# Service-Specific Design Rules

## Azure Functions

- Default to the Python v2 programming model when the codebase is Python.
- Target a GA Python version that is at least the Lambda runtime (default 3.12). Use Flex Consumption by default; it is required above Python 3.12 because Linux Consumption stops at 3.12. Re-check https://learn.microsoft.com/azure/azure-functions/supported-languages at design time.
- Use Elastic Premium only when always-ready instances beyond Flex Consumption or a documented feature gap require it.
- Every Function App must use managed identity for downstream Azure access.
- Every Function App exposes anonymous `GET /api/health` returning HTTP 200 `{"status":"ok"}` (Section 6.0).
- HTTP functions sit behind Azure API Management (see below); document any Functions-HTTP-only exception in Section 3.4.
- Document trigger type, retry model, and idempotency expectations in Section 6.

## Azure API Management

- Default target for AWS API Gateway REST and HTTP APIs, fronting Azure Functions. AVM module `avm/res/api-management/service`.
- SKU: `Consumption` for dev, `StandardV2` for prod. Standard v2 supports virtual network integration to reach private backends; Consumption does not.
- Map API Gateway features: stages to environments or revisions, usage plans and API keys to products and subscriptions, Lambda authorizers to `validate-jwt` policies with Microsoft Entra ID or External ID, request validation and mapping templates to policies, throttling to `rate-limit-by-key`.
- Import Function App APIs from the Function App and authenticate APIM to Functions with managed identity or function keys stored as named values backed by Key Vault.
- Add Azure Front Door with WAF in front of APIM only when CloudFront, AWS WAF, or global edge routing exists in the source. Document the choice in Section 4.1.
- Functions HTTP only (no APIM) is allowed only as a documented exception in Section 3.4 with the reason (for example a single internal webhook).

## Azure Static Web Apps

- Design only when Phase 1 found a static site (S3 website hosting, or CloudFront with an S3 origin). Otherwise Section 13 says `No frontend`.
- Phase 3b copies the static assets to `outputs/frontend/`; the deployer deploys them. Rewrite API base URLs to the APIM gateway URL.
- Use the Standard plan when custom authentication, private endpoints, or an SLA is needed; Free otherwise. AVM module `avm/res/web/static-site`.

## Azure Managed Redis

- Target for ElastiCache. Do not use Azure Cache for Redis Basic, Standard, or Premium (retiring 2028-09-30).
- Choose the tier (Memory Optimized, Balanced, Compute Optimized, Flash Optimized) from memory size and throughput evidence; Balanced is the usual starting point.
- Treat it as a cache. Plan cache warm-up, not data copy, unless the source uses Redis as a system of record.

## Azure Blob Storage

- Disable anonymous public access unless a public object hosting requirement is explicitly documented.
- Choose Hot, Cool, or Archive from measured access patterns, not guesswork.
- Prefer private endpoints and private DNS for application access.
- Record lifecycle policies if uploads, processed artifacts, or logs require retention management.
- Document encryption, replication, and container separation requirements.

## Azure Service Bus

- Prefer queues for point-to-point processing (SQS) and topics/subscriptions for fan-out (SNS default target).
- Use Event Grid instead of Service Bus topics only for discrete event notifications to reactive handlers, recorded in Section 3.4.
- Use Standard by default; justify Premium only for throughput isolation, VNet, or advanced feature needs.
- Capture retry, lock duration, dead-letter handling, and poison message behavior.
- Use managed identity or secure secret retrieval for connection details; avoid embedding connection strings in code.
- Make downstream consumers idempotent and document that expectation in Section 6.

## Azure Cosmos DB

- Choose the API and partition key deliberately; both decisions must be documented.
- Use serverless or autoscale when workload shape is variable and the discovery data supports it.
- Document consistency level, backup strategy, and regional distribution explicitly.
- If change feed replaces DynamoDB Streams or other eventing, record the operational tradeoffs.
- Capture private endpoint and network boundary expectations in Section 8.

## Relational Databases (engine-matched)

- Keep the source engine: RDS or Aurora PostgreSQL to Azure Database for PostgreSQL Flexible Server, RDS or Aurora MySQL to Azure Database for MySQL Flexible Server, RDS SQL Server to Azure SQL Database.
- Use Azure SQL Managed Instance only when the inventory shows instance-scoped SQL Server features (SQL Agent jobs, cross-database queries, CLR, linked servers); it needs a delegated subnet.
- Azure HorizonDB is in preview; use it for Aurora PostgreSQL only with a documented production exception.
- Read the `rds-to-azure-databases` skill for engine detail.

## Azure Database for PostgreSQL

- Use Flexible Server unless a stronger reason exists.
- Prefer private networking and managed backups by default.
- Size from current CPU, memory, storage, and connection evidence rather than a best guess.
- Document HA, maintenance window, connection pooling, and migration cutover considerations.
- If cost or latency pressure suggests a different data tier, explain why PostgreSQL remains the correct choice.

## Azure Key Vault

- Enable soft delete and purge protection.
- Prefer RBAC authorization mode over legacy access policies unless a specific integration requires otherwise.
- Minimize the number of secrets by preferring managed identity to direct credentials.
- Document certificate, secret rotation, and bootstrap requirements.
- Show every consumer of each secret or certificate in Sections 7 and 11.

## Azure Front Door

- Use Front Door when the source uses CloudFront or AWS WAF, or when global routing, edge WAF, or TLS termination at the edge is required. For APIs it sits in front of API Management, not instead of it.
- Choose Standard unless Premium is required for advanced private origin or security features.
- Document custom domains, health probes, origin failover, and caching behavior.
- Label every edge to Front Door in the architecture diagram with protocol and auth context.
- Capture WAF rules, rate limiting, and bot or geo protections in Section 7.
