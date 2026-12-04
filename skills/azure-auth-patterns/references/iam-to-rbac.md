# IAM Policy to Azure RBAC Translation

Use this reference to translate the IAM roles and policies captured in `outputs/aws-migration-artifacts/aws-inventory.json` into Azure role assignments. AWS IAM and Azure RBAC differ in evaluation model, so translate intent, not syntax.

## Semantic Differences

| AWS IAM concept | Azure equivalent | Notes |
|---|---|---|
| IAM role assumed by a Lambda function | System-assigned managed identity on the Function App | Use a user-assigned identity only when several resources share it |
| Identity-based policy `Allow` statement | Role assignment (built-in role preferred) at the narrowest scope that covers the `Resource` ARNs | Azure RBAC is additive: the union of all assignments applies |
| Explicit `Deny` statement | Azure Policy (deny effect) for configuration rules; deny assignments exist but are created only by Azure-managed features | RBAC role definitions cannot express Deny; `NotActions` only subtracts from that role's own grant |
| `Condition` block (tags, source IP, MFA, encryption) | Azure ABAC role assignment conditions (Storage blobs and queues), network rules and private endpoints (source IP or VPC), Conditional Access (MFA) | ABAC supports a limited set of actions; record unsupported conditions as open questions |
| Resource-based policy (S3 bucket policy, SQS queue policy, KMS key policy) | Role assignment scoped to the target resource (storage account, container, queue, key vault) | Access is granted to the principal; no policy document is attached to the resource |
| Cross-account access (`sts:AssumeRole` into another account) | Role assignment for the identity in the other subscription (same tenant), or workload identity federation across tenants | Subscriptions in one tenant share Microsoft Entra ID |
| Permission boundary | No direct equivalent | Approximate with management-group Azure Policy and Privileged Identity Management; document the gap |
| Service control policy (SCP) | Azure Policy at management group scope | Governs what can be deployed, not who can call data APIs |
| Wildcard actions (`s3:*`, `dynamodb:*`) | The narrowest data-plane role that covers the API calls actually used | Avoid `Contributor` or `Owner` for data access |
| IAM user access keys used by an app | Managed identity; never a client secret | Long-lived keys are not migrated |

## Translation Procedure

1. For each Lambda function, read its role and `permissions` from `aws-inventory.json`.
2. Group the `Allow` actions by AWS service and by `Resource` ARN.
3. Map each group to a built-in role with the table below and to a scope: the Azure resource that replaces the ARN, or a child scope such as a blob container when the ARN names one bucket.
4. Record every `Deny`, `Condition`, permission boundary, or cross-account statement in the design document security section as an Azure Policy, an ABAC condition, a network control, or an open question.
5. Emit Azure RBAC assignments in Bicep with `Microsoft.Authorization/roleAssignments` and Cosmos DB data-plane assignments with `Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments`.

## Action-to-Role Map

| AWS actions in the policy | Azure role | Scope |
|---|---|---|
| `s3:GetObject`, `s3:ListBucket` | Storage Blob Data Reader | Storage account or container |
| `s3:PutObject`, `s3:DeleteObject` (with or without reads) | Storage Blob Data Contributor | Storage account or container |
| `dynamodb:GetItem`, `Query`, `Scan`, `BatchGetItem` | Cosmos DB Built-in Data Reader (data plane, `00000000-0000-0000-0000-000000000001`) | Account `/`, `/dbs/<db>`, or `/dbs/<db>/colls/<container>` |
| `dynamodb:PutItem`, `UpdateItem`, `DeleteItem`, `BatchWriteItem` | Cosmos DB Built-in Data Contributor (data plane, `00000000-0000-0000-0000-000000000002`) | Account `/`, `/dbs/<db>`, or `/dbs/<db>/colls/<container>` |
| `sqs:SendMessage` | Azure Service Bus Data Sender | Queue or namespace |
| `sqs:ReceiveMessage`, `sqs:DeleteMessage` | Azure Service Bus Data Receiver | Queue or namespace |
| `sns:Publish` (Service Bus topic target) | Azure Service Bus Data Sender | Topic |
| `sns:Publish` (Event Grid target) | EventGrid Data Sender | Event Grid topic |
| `kinesis:PutRecord`, `PutRecords` | Azure Event Hubs Data Sender | Event hub |
| `kinesis:GetRecords` and related reads | Azure Event Hubs Data Receiver | Event hub |
| `secretsmanager:GetSecretValue`, `ssm:GetParameter` (SecureString) | Key Vault Secrets User | Key vault |
| `secretsmanager:PutSecretValue`, `CreateSecret` | Key Vault Secrets Officer | Key vault |
| `kms:Encrypt`, `kms:Decrypt` | Key Vault Crypto User | Key vault or key |
| `logs:CreateLogStream`, `logs:PutLogEvents` | None for the default Application Insights integration; Monitoring Metrics Publisher when ingestion uses Entra authentication | Application Insights resource |
| `lambda:InvokeFunction` | None; call the target through API Management or an HTTP trigger with Entra authentication | n/a |

## Worked Example

Inventory fragment:

```json
{
  "iam_role": "orders-fn-role",
  "permissions": [
    { "effect": "Allow", "actions": ["s3:GetObject", "s3:PutObject"], "resources": ["arn:aws:s3:::orders-uploads/*"] },
    { "effect": "Allow", "actions": ["dynamodb:PutItem", "dynamodb:GetItem"], "resources": ["arn:aws:dynamodb:*:*:table/Orders"] },
    { "effect": "Deny", "actions": ["s3:DeleteObject"], "resources": ["arn:aws:s3:::orders-uploads/*"] }
  ]
}
```

| Statement | Azure result |
|---|---|
| S3 get and put on `orders-uploads` | Storage Blob Data Contributor on the `orders-uploads` container. That role includes delete, so the Deny below needs a separate control |
| DynamoDB put and get on `Orders` | Cosmos DB Built-in Data Contributor at data-plane scope `/dbs/<db>/colls/orders` |
| Deny `s3:DeleteObject` | No RBAC equivalent. Enable blob soft delete or an immutability policy, or use a custom role without the blob delete data action; record the decision in the design document |

## References

| Topic | Link |
|---|---|
| Azure RBAC overview | https://learn.microsoft.com/azure/role-based-access-control/overview |
| Azure deny assignments | https://learn.microsoft.com/azure/role-based-access-control/deny-assignments |
| Azure ABAC conditions | https://learn.microsoft.com/azure/role-based-access-control/conditions-overview |
| Azure built-in roles | https://learn.microsoft.com/azure/role-based-access-control/built-in-roles |
| Cosmos DB data-plane RBAC | https://learn.microsoft.com/azure/cosmos-db/how-to-connect-role-based-access-control |
| AWS to Azure security and identity comparison | https://learn.microsoft.com/azure/architecture/aws-professional/security-identity |
| AWS IAM policy evaluation logic | https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic.html |
