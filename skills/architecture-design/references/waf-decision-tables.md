# WAF Decision Tables by Service Type

Use these tables to justify service selection. Document the chosen row or the reason for deviating.

| Service type | Default Azure choice | Security decision | Reliability decision | Cost decision | Performance decision | Operational decision |
|---|---|---|---|---|---|---|
| API ingress (from API Gateway) | Azure API Management (Consumption dev, StandardV2 prod) fronting Functions | Policies for JWT validation, rate limits, subscription keys | Standard v2 has an SLA; availability zones need a Premium tier (check the APIM features page) | Consumption pay-per-call in dev | Gateway caching and policies | Central API versioning and products |
| Public edge ingress (from CloudFront or AWS WAF) | Azure Front Door Standard or Premium | WAF, origin shielding, TLS termination | Global edge presence and health probes | Use Standard unless Premium features are required | Edge caching and routing reduce latency | Centralized ingress policy and cert management |
| Stateless API / event handler | Azure Functions (Flex Consumption) | Managed identity, least privilege, no secrets in code | Flex Consumption with always-ready instances for low cold-start tolerance; VNet integration supported | Serverless-first to minimize idle cost | Scale on demand | Simple deploy and strong platform integration |
| Async messaging | Azure Service Bus | RBAC over connection strings | Dead-lettering and duplicate detection if needed | Standard unless Premium isolation/features are required | Reliable queue/topic throughput | Mature ops model and diagnostics |
| Object storage | Azure Blob Storage | Disable public access, use private endpoints | Redundancy tier based on RPO/RTO | Hot/Cool/Archive chosen by access pattern | High throughput for binary payloads | Native lifecycle policies |
| Document / event store | Azure Cosmos DB | RBAC or managed identity access where supported | Multi-region only if explicitly required | Serverless/autoscale for variable load | Low-latency global data model | Rich diagnostics and backup options |
| Relational database | Engine-matched: PostgreSQL or MySQL Flexible Server, Azure SQL Database for SQL Server | Private access, Entra auth where feasible | Zone redundancy only if justified | Burstable or General Purpose sized from evidence | Right-size compute and storage independently | Managed backups and patching |
| In-memory cache | Azure Managed Redis | Entra authentication, private endpoint | Zone redundancy and persistence options by tier | Size tier from memory and throughput evidence | Sub-millisecond reads | Managed patching; Redis version upgrades |
| Static frontend (only if found in Phase 1) | Azure Static Web Apps | No secrets in client code | Global static content distribution | Free plan unless Standard features needed | Edge-served assets | Built-in GitHub Actions deploy |
| Secret store | Azure Key Vault | Purge protection, soft delete, RBAC | Geo-redundancy only if required | Low infrastructure overhead | Acceptable performance for secret lookups | Centralized secret and certificate lifecycle |
