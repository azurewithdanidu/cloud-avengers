# AWS to Azure to AVM Module Mapping

Human-readable view of the AVM module choice for each AWS service. The machine-readable source of truth is `skills/aws-to-azure-mapping/references/service-catalogue.json`; resolve a CloudFormation type with `skills/aws-to-azure-mapping/scripts/lookup-service.sh <AWS::Service::Type>` (or `lookup-service.ps1 -ResourceType <type>`). When this table and the catalogue disagree, follow the catalogue and report the drift in `outputs/bicep-templates/README.md` under `## Open Questions`. The design document (`outputs/azure-architecture-output/design-document.md`, section `5. Bicep Module Spec`) overrides both when it records a documented exception.

Module paths were checked against the [AVM Bicep resource module index](https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-resource-modules/) and [pattern module index](https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-pattern-modules/) in December 2026. Resolve versions with `scripts/resolve-avm-version.sh` before pinning.

## Compute

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| Lambda (event-driven) | Azure Functions (Flex Consumption, or Linux Consumption for Python up to 3.12) | `res/web/site` (kind `functionapp,linux`) + `res/web/serverfarm` |
| Lambda (container image) | Azure Container Apps Job, or Functions on Container Apps | `res/app/job` + `res/app/managed-environment` |
| ECS / Fargate | Azure Container Apps | `res/app/container-app` + `res/app/managed-environment` (see `containers-to-aca-aks` skill) |
| EKS | AKS | `res/container-service/managed-cluster` or `ptn/azd/aks` |
| ECR | Azure Container Registry | `res/container-registry/registry` |
| EC2 | Azure Virtual Machine | `res/compute/virtual-machine` |
| Elastic Beanstalk | App Service | `res/web/site` (kind `app,linux`) + `res/web/serverfarm` |
| Step Functions | Durable Functions (code, hosted in the Function App) or Logic Apps | `res/web/site`, or `res/logic/workflow` (see `step-functions-to-durable-functions` skill) |

## API and Integration

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| API Gateway REST API / HTTP API (default) | Azure API Management fronting Azure Functions. SKU `Consumption` for dev, `StandardV2` for prod | `res/api-management/service` (APIs, operations, and a Functions backend via the `apis` and `backends` parameters) + `res/web/site` for the backend |
| API Gateway (documented exception) | Azure Functions HTTP trigger only | `res/web/site`. Allowed only when the design document records the exception |
| API Gateway usage plans, API keys | APIM products and subscriptions | `res/api-management/service` (`products`, `subscriptions` parameters) |
| API Gateway Lambda/Cognito authorizers | APIM `validate-jwt` policy with Microsoft Entra ID, or Easy Auth on the Function App | `res/api-management/service` (`policies`) |
| API Gateway WebSocket API | Azure Web PubSub + Functions | `res/signal-r-service/web-pub-sub` |
| AppSync | APIM GraphQL API (synthetic or pass-through) | `res/api-management/service` (`apiType: 'graphql'`). Partial: resolvers need manual rewrite |

Worked example (APIM in `main.compute.bicep` with a Function App backend): `skills/iac-transformation/references/api-gateway-to-apim.md`.

## Storage

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| S3 | Azure Blob Storage | `res/storage/storage-account` (kind `StorageV2`) |
| S3 static website | Azure Static Web Apps | `res/web/static-site` |
| EFS | Azure Files | `res/storage/storage-account` (file services enabled) |
| EBS | Managed Disk | `res/compute/disk` |

## Database

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| RDS PostgreSQL | Azure Database for PostgreSQL Flexible Server | `res/db-for-postgre-sql/flexible-server` |
| RDS MySQL / RDS MariaDB | Azure Database for MySQL Flexible Server | `res/db-for-my-sql/flexible-server` |
| RDS SQL Server (default) | Azure SQL Database | `res/sql/server` (with `databases`) |
| RDS SQL Server with instance-scoped features (SQL Agent jobs, cross-database queries, CLR, linked servers) | Azure SQL Managed Instance | `res/sql/managed-instance` (needs a delegated subnet in `networking`) |
| Aurora PostgreSQL | Azure Database for PostgreSQL Flexible Server | `res/db-for-postgre-sql/flexible-server` (keep the engine; validate extensions and replicas) |
| Aurora MySQL | Azure Database for MySQL Flexible Server | `res/db-for-my-sql/flexible-server` (keep the engine) |
| Aurora Serverless v2 | Same engine as above with a burstable or autoscaling compute tier | Same module as the engine |
| DynamoDB | Azure Cosmos DB for NoSQL | `res/document-db/database-account` |
| DocumentDB | Azure Cosmos DB for MongoDB vCore | `res/document-db/mongo-cluster` |
| ElastiCache (Redis OSS or Valkey) | Azure Managed Redis | `res/cache/redis-enterprise` |
| ElastiCache Memcached | Azure Managed Redis (no Memcached service; client change required) | `res/cache/redis-enterprise` |
| MemoryDB | No direct equivalent. Azure Managed Redis with persistence; validate durability needs | `res/cache/redis-enterprise` |

Azure Cache for Redis (`res/cache/redis`) retires on September 30, 2028. Do not use it for new migrations. See `rds-to-azure-databases` for engine-aware details.

## Messaging and Events

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| SQS | Azure Service Bus queue | `res/service-bus/namespace` |
| SNS fan-out to SQS or Lambda that needs durable delivery | Azure Service Bus topics and subscriptions | `res/service-bus/namespace` |
| SNS discrete event notifications | Azure Event Grid custom topic | `res/event-grid/topic` (or `res/event-grid/namespace`) |
| SNS email, SMS, or mobile push | Azure Notification Hubs (push); Microsoft 365 High Volume Email or a specialized communications provider for email and SMS (Azure Communication Services Email and SMS retire on 30 September 2028). Manual path | None for email and SMS. Notification Hubs has no AVM module, so declare `Microsoft.NotificationHubs/namespaces` directly and record it in the README |
| EventBridge | Azure Event Grid | `res/event-grid/namespace`, `res/event-grid/topic`, or `res/event-grid/system-topic` |
| Kinesis Data Streams | Azure Event Hubs | `res/event-hub/namespace` |

See `eventing-and-messaging` for scenario rules.

## Security and Identity

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| IAM Role (service) | Managed identity (system-assigned on the resource, or user-assigned) | `res/managed-identity/user-assigned-identity` |
| IAM Policy attached to a role | Azure RBAC role assignment | `roleAssignments` parameter on the target AVM module, or `ptn/authorization/resource-role-assignment` |
| IAM Role (user, subscription or RG scope) | Azure RBAC role assignment | `ptn/authorization/role-assignment` |
| Secrets Manager | Azure Key Vault (secrets) | `res/key-vault/vault` |
| KMS | Azure Key Vault (keys) | `res/key-vault/vault` |
| SSM Parameter Store | Azure App Configuration (or Key Vault for secure strings) | `res/app-configuration/configuration-store` |

## Networking

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| VPC | Virtual Network | `res/network/virtual-network` |
| Security Group / NACL | Network Security Group | `res/network/network-security-group` |
| ALB | Application Gateway | `res/network/application-gateway` |
| NLB | Azure Load Balancer | `res/network/load-balancer` |
| Route 53 (public) | Azure DNS zone | `res/network/dns-zone` |
| Route 53 (private) | Private DNS zone | `res/network/private-dns-zone` |
| VPC Endpoint | Private Endpoint | `res/network/private-endpoint` (or the `privateEndpoints` parameter on the service module) |
| NAT Gateway | NAT Gateway | `res/network/nat-gateway` |
| CloudFront | Azure Front Door | `res/cdn/profile` (`res/network/front-door` is deprecated) |
| VPC Peering | VNet peering | `peerings` parameter of `res/network/virtual-network` (no standalone module) |
| Transit Gateway | Azure Virtual WAN | `res/network/virtual-wan` or `ptn/network/virtual-wan` |
| Direct Connect | ExpressRoute | `res/network/express-route-circuit` |

See `networking-migration` for topology decisions.

## Monitoring

| AWS Service | Azure Equivalent | AVM Module |
|---|---|---|
| CloudWatch Logs | Log Analytics workspace | `res/operational-insights/workspace` |
| CloudWatch Alarms (metric) | Azure Monitor metric alert | `res/insights/metric-alert` |
| CloudWatch Logs Insights alarms | Azure Monitor log search alert | `res/insights/scheduled-query-rule` |
| X-Ray | Application Insights | `res/insights/component` |
| CloudTrail | Activity log diagnostic setting | `res/insights/diagnostic-setting` |

## Pattern Modules (Prefer When Available)

- Multi-spoke hub networking: `ptn/network/hub-networking`
- AKS full cluster: `ptn/azd/aks`
- Container Apps full stack: `ptn/azd/container-apps-stack`
- Private DNS zones for Private Link: `ptn/network/private-link-private-dns-zones`
- RBAC role assignment at subscription or RG scope: `ptn/authorization/role-assignment`
- RBAC role assignment on one resource in another group's resource group: `ptn/authorization/resource-role-assignment`
- AI Foundry stack: `ptn/ai-ml/ai-foundry`

## No AVM Module

Use a raw `resource` declaration only when no AVM module exists (for example `Microsoft.NotificationHubs/namespaces`), and list it under `## Raw resources` in `outputs/bicep-templates/README.md` with the API version used.
