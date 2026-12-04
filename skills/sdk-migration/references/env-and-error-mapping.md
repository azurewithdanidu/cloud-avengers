# Environment Variable and Error Code Mapping

## Reserved Environment Variable Names

The following names are **reserved by the Azure Functions host** — using them causes silent overrides or runtime failures:

| Reserved Name | Use Instead |
|---|---|
| `CONTAINER_NAME` | `BLOB_CONTAINER_NAME` |
| `WEBSITE_*` (any prefix) | Choose a non-WEBSITE_ prefix |
| `FUNCTIONS_*` (any prefix) | Choose a non-FUNCTIONS_ prefix |
| `AzureWebJobs*` (any prefix) | Choose a non-AzureWebJobs prefix |

When renaming env vars during migration, also update: application code, Key Vault secret names, Bicep parameter files (app settings section), and GitHub Actions secrets.

## Environment Variable Mapping

| AWS Variable | Azure Replacement | Source |
|---|---|---|
| `AWS_REGION` | `AZURE_LOCATION` | App setting |
| `S3_BUCKET_NAME` | `AZURE_STORAGE_ACCOUNT_NAME` | App setting |
| `CONTAINER_NAME` | `BLOB_CONTAINER_NAME` | App setting (reserved name!) |
| `DYNAMODB_TABLE` | `COSMOS_ENDPOINT` + `COSMOS_DB` + `COSMOS_CONTAINER` | App settings |
| `SQS_QUEUE_URL` | `SERVICE_BUS_NAMESPACE` + `QUEUE_NAME` | App settings |
| `SECRET_NAME` | `MY_SECRET` (KV ref) | Key Vault reference |
| `AWS_ACCESS_KEY_ID` | Removed — use `DefaultAzureCredential` | N/A |
| `AWS_SECRET_ACCESS_KEY` | Removed — use `DefaultAzureCredential` | N/A |

## Error Code Equivalence

| AWS Error Code | Azure Equivalent | Notes |
|---|---|---|
| `NoSuchKey` | `BlobNotFound` (404) | Object/blob not found |
| `AccessDenied` | `AuthorizationPermissionMismatch` (403) | RBAC not assigned |
| `ResourceNotFoundException` | `CosmosHttpResponseError` (404) | Item not found |
| `ConditionalCheckFailedException` | `CosmosHttpResponseError` (412) | Optimistic concurrency failure |
| `ThrottlingException` | `HttpResponseError` (429) | Rate limited |
| `ServiceUnavailableException` | `ServiceRequestError` (503) | Transient error — retry |

## Retry, Throttling, and Consistency

AWS SDKs and Azure SDKs retry differently, and the data stores have different consistency defaults. Port these behaviors explicitly instead of assuming the defaults match.

| AWS behavior | Azure equivalent | What to change |
|---|---|---|
| boto3 retry modes (`legacy`, `standard`, `adaptive`) configured with `botocore.config.Config(retries=...)` | Azure SDK `RetryPolicy` (exponential by default); configure with `retry_total`, `retry_backoff_factor`, and `retry_backoff_max` client keyword arguments | Remove botocore config; set equivalent client kwargs only when the Lambda overrode defaults |
| DynamoDB `ProvisionedThroughputExceededException` retried by the SDK | Cosmos DB HTTP 429 with `x-ms-retry-after-ms`; the Cosmos DB SDKs retry 429s automatically | Keep application-level retry only for business retries; size RU/s or use autoscale |
| DynamoDB eventually consistent reads by default, `ConsistentRead=True` for strong reads | Cosmos DB account default consistency (Session is the usual default); strong reads need Strong or Bounded Staleness at account level | Record the consistency level in design-document Section 6; Session gives read-your-writes within one client |
| S3 strong read-after-write consistency | Azure Blob Storage strong consistency | No change |
| SQS visibility timeout and redrive policy (`maxReceiveCount`) | Service Bus lock duration and `MaxDeliveryCount` with automatic dead-lettering | Map `maxReceiveCount` to `MaxDeliveryCount`; long handlers need lock renewal (the Functions trigger renews automatically) |
| SQS standard queue at-least-once, unordered delivery | Service Bus at-least-once delivery; sessions for FIFO ordering | Keep handlers idempotent; map FIFO queues to session-enabled queues |
| Lambda async invocation retries (2 by default) and on-failure destinations | Functions trigger-specific retries: Service Bus, Blob, and Queue retry through the binding extension (`host.json`), Event Grid through the event subscription, and function-level retry policies apply to Cosmos DB, Event Hubs, Kafka, and Timer triggers | Do not assume Lambda's automatic async retries; configure dead-lettering or a retry policy per trigger |

References: [Azure SDK for Python retry configuration](https://learn.microsoft.com/azure/developer/python/sdk/azure-sdk-library-usage-patterns), [Cosmos DB consistency levels](https://learn.microsoft.com/azure/cosmos-db/consistency-levels), [Azure Functions error handling and retries](https://learn.microsoft.com/azure/azure-functions/functions-bindings-error-pages).
