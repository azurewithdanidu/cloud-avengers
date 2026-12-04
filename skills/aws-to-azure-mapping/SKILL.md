---
name: aws-to-azure-mapping
description: 'Look up the Azure target, AVM module, migration tier, and data-migration needs for any AWS CloudFormation resource type from the machine-readable service catalogue. Use when: choosing an Azure equivalent for an AWS service, populating design-document.md Section 3 or service-mapping.md, routing unknown or manual resource types, or translating IAM permissions to Azure RBAC.'
---

# AWS-to-Azure Mapping Skill

## Purpose

Give every AWS resource in the inventory one consistent Azure target. The source of truth is the machine-readable catalogue, not prose tables, so discovery, design, IaC, cost, and validation read the same facts.

## Source of Truth

| File | Role |
|---|---|
| `references/service-catalogue.json` | One entry per AWS service prefix (`AWS::<Service>`) with `azure_target`, `tier` (`full`, `partial`, `manual`), `migration_pattern`, `data_migration`, `owner_skill`, `avm_modules`, and per-resource-type overrides |
| `scripts/lookup-service.sh <AWS::Service::Type>` | Bash lookup (needs `jq`). Prints one merged JSON object. Exit 0 found, 3 service prefix not in catalogue, 2 usage error |
| `scripts/lookup-service.ps1 -ResourceType <type>` | Same lookup on PowerShell 7+ |

The summary table below is for humans only. When it and the catalogue disagree, the catalogue wins; report the drift instead of editing around it.

## When to Use

- Before selecting any Azure service as a replacement for an AWS service
- When populating `design-document.md` Section 3 or `service-mapping.md`
- When a resource type is unknown, `manual`, or listed in `unmapped-resources.md`
- When translating IAM roles and policies into Azure RBAC (Section 7)

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | Resource types to map |
| `outputs/aws-migration-artifacts/unmapped-resources.md` | Types Phase 1 could not catalogue |
| `references/service-catalogue.json` | Canonical mapping data |

## Process

1. For each resource type in `aws-inventory.json`, run `lookup-service` (Bash first, then `pwsh`). These scripts are read-only and allowed in every phase.
2. Exit 0: use `azure_target`, `avm_module`, `tier`, and `data_migration` from the output. If `owner_skill` names a category skill (for example `rds-to-azure-databases`, `eventing-and-messaging`, `networking-migration`, `containers-to-aca-aks`, `step-functions-to-durable-functions`), read that skill before finalizing the design.
3. Exit 3, or `tier: manual`: never drop the resource. List it in `design-document.md` `### 3.2 Open Questions / Gaps`, route it to `skills/migration-assessment/references/manual-migration-checklist.md`, and look up a candidate target with Microsoft Learn MCP (`microsoft_docs_search`, then `microsoft_docs_fetch`). Cite the Learn URL.
4. Any `data_migration` value other than `none` adds a row to `data-migration-plan.md` (see `architecture-design` and the `data-migration` skill).
5. Map IAM as described in IAM to RBAC below.
6. If the catalogue or lookup scripts are missing, stop and record a Phase 2 blocker naming the missing file; do not fall back to memory.

## Summary Table (human reference)

| AWS | Default Azure target | Decision notes |
|---|---|---|
| Lambda | Azure Functions (Flex Consumption) | Python v2 model; GA Python version at least the Lambda runtime |
| API Gateway (REST and HTTP APIs) | Azure API Management fronting Azure Functions | `Consumption` in dev, `StandardV2` in prod; AVM `avm/res/api-management/service`. Functions HTTP only is a documented exception in Section 3.4 |
| API Gateway WebSocket API | Azure Web PubSub with Functions | Partial; design per message pattern |
| S3 | Azure Blob Storage | Static website buckets also produce an Azure Static Web Apps frontend (Section 13) |
| DynamoDB | Azure Cosmos DB for NoSQL | Choose partition key deliberately; Streams map to change feed |
| RDS / Aurora PostgreSQL | Azure Database for PostgreSQL Flexible Server | Engine-matched. Azure HorizonDB is preview; production only by documented exception |
| RDS / Aurora MySQL | Azure Database for MySQL Flexible Server | Engine-matched |
| Aurora Serverless v2 | Same-engine Flexible Server (burstable or autoscaling storage) | Azure SQL Database serverless only when already re-platforming to SQL Server |
| RDS SQL Server | Azure SQL Database | Azure SQL Managed Instance only when the inventory shows instance-scoped features (SQL Agent jobs, cross-database queries, CLR, linked servers) |
| ElastiCache (Redis OSS, Valkey, Memcached) | Azure Managed Redis | Azure Cache for Redis (Basic, Standard, Premium) retires 2028-09-30; do not target it. Memcached clients must switch to a Redis client |
| MemoryDB | No direct equivalent | Persistent database as system of record plus Azure Managed Redis as cache |
| SQS | Azure Service Bus queues | FIFO uses sessions |
| SNS | Azure Service Bus topics | Default for durable application-to-application fan-out (SNS to SQS or Lambda). Event Grid only for discrete event notifications, recorded in Section 3.4. Email, SMS, and mobile push subscriptions take the manual path: Notification Hubs for push; Microsoft 365 High Volume Email or a specialized communications provider for email and SMS (Azure Communication Services Email and SMS retire on 30 September 2028) |
| EventBridge | Azure Event Grid | Compare filtering, retry, and dead-lettering |
| Kinesis Data Streams | Azure Event Hubs | Kafka-compatible endpoint available |
| Step Functions | Durable Functions | Logic Apps for low-code flows |
| Cognito user pools | Microsoft Entra External ID (external tenant) | Azure AD B2C is no longer sold to new customers (since 2025-05-01); keep B2C only for existing B2C tenants |
| Cognito identity pools | No direct equivalent | Managed identity or workload identity federation per client type |
| IAM roles and policies | Managed identity plus Azure RBAC | See IAM to RBAC below |
| Secrets Manager / KMS | Azure Key Vault (secrets, keys) | RBAC authorization mode, purge protection |
| CloudFront | Azure Front Door | Static site plus CloudFront maps to Static Web Apps (with Front Door only if required) |
| VPC / Security Groups | Virtual Network / NSGs | See networking-migration |
| CloudWatch / X-Ray | Azure Monitor, Log Analytics, Application Insights | KQL replaces Logs Insights |
| CloudFormation / SAM | Bicep with Azure Verified Modules | Subscription-scope group templates |

## IAM to RBAC

The single source for IAM semantics, the action-to-role map, and a worked example is [`../azure-auth-patterns/references/iam-to-rbac.md`](../azure-auth-patterns/references/iam-to-rbac.md). Phase 2 additions:

- Record one row per assignment in `design-document.md` Section 7 (IAM role or policy, Azure principal, Azure role, scope, deny or condition handling).
- Prefer a user-assigned identity when the identity must exist before the app (for example, RBAC assigned in an earlier group template).
- Cross-account operator access maps to Azure Lighthouse; out-of-scope accounts go to the manual-migration checklist.
- Unmappable statements (permission boundaries, unsupported conditions) go to `### 3.2 Open Questions / Gaps`.

## Rules

- Never pick AKS for a workload that fits Azure Container Apps (stateless, HTTP-driven, KEDA-scalable).
- API ingress defaults to Azure API Management fronting Functions. Functions HTTP only requires a documented exception.
- Always default to single region unless `assessment-report.md` flags a multi-region requirement.
- Serverless-first: Functions, then Container Apps, then AKS. Document any deviation.
- Never target retired or end-of-sale services for new designs (Azure Cache for Redis Basic/Standard/Premium, Azure AD B2C for new tenants).
- Unknown and `manual` types are never dropped.

## Outputs

- Rows in `design-document.md` Section 3 and `service-mapping.md`
- Gaps in `### 3.2 Open Questions / Gaps`
- Stores for `data-migration-plan.md`

## References

### Microsoft Learn: Azure for AWS professionals

| Topic | Link |
|---|---|
| Overview and service index | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/ |
| Compute comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/compute |
| Database comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/databases |
| Messaging comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/messaging |
| Networking comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/networking |
| Storage comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/storage |
| Security and identity comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/security-identity |
| Accounts and subscriptions comparison | https://learn.microsoft.com/en-us/azure/architecture/aws-professional/accounts |

### Service facts used in the summary table

| Topic | Link |
|---|---|
| API Management features by tier | https://learn.microsoft.com/en-us/azure/api-management/api-management-features |
| API Management v2 tiers | https://learn.microsoft.com/en-us/azure/api-management/v2-service-tiers-overview |
| Import a Function App into API Management | https://learn.microsoft.com/en-us/azure/api-management/import-function-app-as-api |
| Azure Managed Redis overview | https://learn.microsoft.com/en-us/azure/redis/overview |
| Azure Cache for Redis retirement FAQ | https://learn.microsoft.com/en-us/azure/azure-cache-for-redis/retirement-faq |
| Microsoft Entra External ID for customers | https://learn.microsoft.com/en-us/entra/external-id/customers/overview-customers-ciam |
| Azure AD B2C end of sale notice | https://learn.microsoft.com/en-us/azure/active-directory-b2c/overview |
| Choose between Event Grid, Event Hubs, and Service Bus | https://learn.microsoft.com/en-us/azure/service-bus-messaging/compare-messaging-services |
| Azure SQL Managed Instance overview | https://learn.microsoft.com/en-us/azure/azure-sql/managed-instance/sql-managed-instance-paas-overview |
| Migrate databases from AWS | https://learn.microsoft.com/en-us/azure/migration/migrate-databases-from-aws |

### AWS Documentation

| Topic | Link |
|---|---|
| CloudFormation resource type reference | https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-template-resource-type-ref.html |
| AWS IAM user guide | https://docs.aws.amazon.com/IAM/latest/UserGuide/introduction.html |
