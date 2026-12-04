# assessment-report.md Output File Structure

`outputs/aws-migration-artifacts/assessment-report.md` must contain all of these sections, in this order:

```markdown
# AWS to Azure Migration Assessment

**Assessment Date:** <ISO date>
**Account:** <account_id> (scope: single-account | organization <organization_id>)
**Regions scanned:** <aws_regions_scanned, primary first>
**Discovery principal:** <role or user ARN>; read_only_verified: true | false (<reason when false>)
**Assessed By:** AWS Discovery Agent

## Executive Summary
- Total Resources: N (unmapped: N)
- Services count: N
- Complexity rating: LOW | MEDIUM | HIGH | CRITICAL
- Estimated effort: N weeks (team of N)
- Recommended approach: rehost / replatform / rearchitect

## Current-State Architecture

(Mermaid diagram; see aws-inventory-scan references/output-schemas.md section 4)

## Service Complexity Matrix

| Service | Logical ID | Count | Complexity | Effort (Days) | Risk Flags | Azure Equivalent | Notes |
|---|---|---|---|---|---|---|---|
| Lambda | UploadFunction | 1 | Medium | 3–4 | Custom layer | Azure Functions | Rewrite handler |
| S3 | UploadsBucket | 1 | Low | 1–2 | None | Azure Blob Storage | Config change |
| IoT | iot-sensor-01 | 1 | High | Manual | Unmapped | See unmapped-resources.md | Manual checklist |

## Data Migration Register

| Resource | Type | Region | Size / items | Catalogue `data_migration` | Notes |
|---|---|---|---|---|---|
| prod-uploads-bucket | AWS::S3::Bucket | us-east-1 | 120 GB | AzCopy S3 to Blob | Versioned |

(Write "No data stores to migrate" when the inventory has none.)

## IaC Sources and Account Scope
- IaC sources: <type, path, migration_path for each iac_sources entry>
- Static site: yes (S3 website / CloudFront + S3: <names>) | no
- Account scope: single account; other accounts in the organization are not assessed

## Dependency Risk Analysis
- Critical path resources (resources that block the most others)
- Cross-service dependency chains
- Network isolation requirements

## Migration Phases (Recommended)

Ordered by dependency (dependencies before dependents):
1. Networking (VPC → VNet, subnets, NSGs)
2. Security (IAM → Managed Identity, Secrets Manager → Key Vault)
3. Storage (S3 → Blob Storage)
4. Database (RDS/DynamoDB → PostgreSQL Flexible/Cosmos DB)
5. Data migration (approved transfer and cutover for every Data Migration Register row)
6. Messaging (SQS/SNS → Service Bus/Event Grid)
7. Compute (Lambda → Azure Functions)
8. API Layer (API Gateway → Azure API Management fronting Azure Functions)
9. Monitoring (CloudWatch → Azure Monitor, X-Ray → App Insights)

## Risk Register

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Lambda layer re-packaging | Medium | High | Extract to requirements.txt |
| DynamoDB Streams → Change Feed | High | Medium | Use Cosmos DB Change Feed processor |
| 1 unmapped resource | High | Medium | Manual-migration checklist |

## Open Questions / Gaps
- Every unmapped resource (link to unmapped-resources.md)
- [Any information needed from the azure-architect agent]

## Next Steps
1. [Specific, actionable item for azure-architect]
2. [...]
```

Rules for the sections:

* Every service in `aws-inventory.json` appears in the Service Complexity Matrix, including unmapped ones (Complexity High, Azure Equivalent "See unmapped-resources.md").
* Data Migration Register: one row per resource whose catalogue entry (`lookup-service`) has `data_migration` other than `none`, or, when the catalogue is unavailable, every S3 bucket, EBS volume, EFS file system, RDS/Aurora instance or cluster, DynamoDB table, DocumentDB/Neptune cluster, ElastiCache/MemoryDB cluster with persistence, OpenSearch domain, and Kinesis stream with retention. Phase 2 turns it into `data-migration-plan.md`.
* API Gateway (REST and HTTP) maps to Azure API Management by default (Consumption for dev, StandardV2 for prod) fronting Azure Functions.
