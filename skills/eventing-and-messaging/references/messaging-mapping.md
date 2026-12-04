# Messaging Mapping Reference

Verified against Microsoft Learn on 2026-12-04. AVM module paths verified in MCR on the same date.

## Decision Rules (first match wins per entity)

| # | AWS entity and usage | Azure target |
|---|---|---|
| 1 | SQS FIFO queue, or a standard queue whose consumers need transactions, duplicate detection, scheduled messages, or dead-lettering | Service Bus queue (sessions for FIFO, duplicate detection for content-based dedup) |
| 2 | SQS standard queue used as a simple high-volume work queue, no DLQ requirement beyond retries, messages up to 64 KB | Azure Queue Storage (record the choice; Service Bus remains the default) |
| 3 | SQS standard queue, any other use | Service Bus queue |
| 4 | SNS topic with SQS or Lambda subscribers (application fan-out) | Service Bus topic with one subscription per subscriber |
| 5 | SNS topic with HTTP or HTTPS endpoint subscribers, or reactive notifications | Event Grid custom topic (or namespace topic) with webhook or Function subscriptions |
| 6 | SNS SMS or email (and SES) | Manual path: Microsoft 365 High Volume Email (internal recipients) or a specialized communications provider from Azure Marketplace. Do not target Azure Communication Services (Email and SMS retire 30 September 2028; onboarding limited since 23 October 2026) |
| 6b | SNS mobile push | Azure Notification Hubs |
| 7 | EventBridge custom bus, rules, and targets | Event Grid custom topic (or namespace topic) with filtered event subscriptions |
| 8 | EventBridge rule on AWS service events (S3, EC2 state) | Event Grid system topic on the equivalent Azure resource (for example Storage `BlobCreated`) |
| 9 | EventBridge Scheduler or scheduled rule (`rate`, `cron`) | Functions timer trigger (NCRONTAB with seconds field) or Logic Apps recurrence |
| 10 | EventBridge Pipes | Function (trigger plus SDK) or Logic Apps; manual review |
| 11 | Kinesis Data Streams | Event Hubs event hub (partitions = shard count, capped by tier) |
| 12 | Kinesis Data Firehose | Event Hubs Capture to Blob or Data Lake; transformations move to a Function or Stream Analytics |
| 13 | MSK (Kafka) | Event Hubs with the Kafka endpoint (Standard, Premium, or Dedicated); HDInsight Kafka or Confluent Cloud on Azure when Kafka Streams, Connect, or broker-level features are required |
| 14 | Amazon MQ (ActiveMQ, JMS) | Service Bus Premium (JMS 2.0); Standard supports only a queue-focused JMS 1.1 subset |
| 15 | Amazon MQ (RabbitMQ) | Service Bus with an AMQP 1.0 client rewrite; manual review of exchanges and bindings |
| 16 | DynamoDB Streams consumer | Cosmos DB change feed trigger (`cosmos_db_trigger`) |

## Attribute Mapping

| AWS attribute | Azure equivalent |
|---|---|
| SQS `VisibilityTimeout` | Service Bus `lockDuration` (max 5 minutes; renew the lock for longer processing); Queue Storage visibility timeout |
| SQS `MessageRetentionPeriod` | Service Bus `defaultMessageTimeToLive` |
| SQS `DelaySeconds` / message timers | Scheduled messages (`ScheduledEnqueueTimeUtc`) |
| SQS `RedrivePolicy.maxReceiveCount` | `maxDeliveryCount`; dead-letter subqueue is built in (`<queue>/$deadletterqueue`) |
| SQS DLQ as a separate queue | Built-in dead-letter subqueue, or `forwardDeadLetteredMessagesTo` another queue |
| SQS FIFO `MessageGroupId` | Session ID (`requiresSession: true`) |
| SQS FIFO `ContentBasedDeduplication` / `MessageDeduplicationId` | Duplicate detection (`requiresDuplicateDetection`, `duplicateDetectionHistoryTimeWindow`) with `MessageId` |
| SQS max message size 256 KB | Service Bus Standard 256 KB; Premium up to 100 MB over AMQP; larger payloads use the claim-check pattern with Blob Storage |
| SNS filter policy (attributes) | Service Bus SQL or correlation filter on application properties; Event Grid advanced filters |
| SNS raw message delivery | Send the body as-is; Service Bus has no envelope |
| EventBridge event pattern | Event Grid subject and advanced filters (`StringIn`, `NumberGreaterThan`, prefix, suffix) |
| EventBridge input transformer | Event Grid input schema mapping (custom topic) or transform in the handler |
| EventBridge retry policy and DLQ | Event Grid retry policy (max attempts, event TTL) and dead-letter destination (Blob container) |
| Kinesis shard count | Partition count (Basic and Standard max 32 per event hub) |
| Kinesis retention (24 hours to 365 days) | Event Hubs retention (Basic 1 day, Standard 7 days, Premium and Dedicated 90 days); longer history via Capture |
| Kinesis enhanced fan-out consumer | Consumer group |

## Lambda Event Source to Functions Trigger

| Lambda event source setting | Functions trigger setting |
|---|---|
| SQS `BatchSize` | `host.json` `extensions.serviceBus.maxMessageBatchSize` with a batch trigger (`cardinality="many"`), or `maxConcurrentCalls` |
| SQS partial batch response | Complete or dead-letter individual messages (`autoCompleteMessages: false` with message actions) |
| Kinesis `StartingPosition`, checkpointing | Event Hubs trigger with consumer group; checkpoints in the Function App storage account |
| Kinesis `BisectBatchOnFunctionError`, `MaximumRetryAttempts` | Function retry policy (`fixed_delay_retry` / `exponential_backoff_retry`) on the Event Hubs trigger |
| SNS subscription to Lambda | Service Bus topic subscription trigger, or Event Grid trigger |
| EventBridge rule target Lambda | Event Grid trigger |
| MSK event source | Event Hubs trigger (Kafka producers keep working against the Kafka endpoint) or the Kafka trigger |

Identity-based connection settings: `ServiceBusConnection__fullyQualifiedNamespace=<namespace>.servicebus.windows.net`, `EventHubConnection__fullyQualifiedNamespace=<namespace>.servicebus.windows.net`.

## AVM Modules

| Resource | Module |
|---|---|
| Service Bus namespace, queues, topics, subscriptions, rules | `avm/res/service-bus/namespace` |
| Event Grid custom topic | `avm/res/event-grid/topic` |
| Event Grid system topic | `avm/res/event-grid/system-topic` |
| Event Grid namespace (namespace topics, MQTT) | `avm/res/event-grid/namespace` |
| Event Hubs namespace, event hubs, consumer groups | `avm/res/event-hub/namespace` |

## Pitfalls

- Service Bus Standard has no private endpoints; a private-by-default design needs Premium.
- Sessions change consumer code (session receivers); a FIFO queue mapped to a non-session queue silently loses ordering.
- Service Bus topics need at least one subscription or messages are discarded; create subscriptions before producers send.
- Event Grid delivers at least once with retries up to 24 hours by default; handlers must be idempotent and respond quickly.
- Event Hubs Basic tier has no Kafka endpoint and allows one consumer group per event hub; do not size Kafka or multi-consumer workloads on Basic.
- Event Hubs Kafka endpoint does not run Kafka Connect or ZooKeeper-dependent tooling; Kafka Streams and transactions are preview on Premium and Dedicated.
- Cron expressions differ: EventBridge uses 6 fields with year; NCRONTAB uses 6 fields with seconds first.
- Drain AWS queues before cutover; messages are not migrated by default.

## Sources

- Messaging comparison: https://learn.microsoft.com/azure/architecture/aws-professional/messaging
- Service Bus overview: https://learn.microsoft.com/azure/service-bus-messaging/service-bus-messaging-overview
- Service Bus quotas: https://learn.microsoft.com/azure/service-bus-messaging/service-bus-quotas
- Service Bus private endpoints (Premium): https://learn.microsoft.com/azure/service-bus-messaging/private-link-service
- Event Grid overview: https://learn.microsoft.com/azure/event-grid/overview
- Event Grid delivery and retry: https://learn.microsoft.com/azure/event-grid/delivery-and-retry
- Event Hubs for Apache Kafka: https://learn.microsoft.com/azure/event-hubs/azure-event-hubs-apache-kafka-overview
- Event Hubs quotas: https://learn.microsoft.com/azure/event-hubs/event-hubs-quotas
- Choose Event Grid, Event Hubs, or Service Bus: https://learn.microsoft.com/azure/service-bus-messaging/compare-messaging-services
- Azure Communication Services retirement guide: https://learn.microsoft.com/azure/communication-services/acs-retirement-and-breaking-changes-guide
- Notification Hubs overview: https://learn.microsoft.com/azure/notification-hubs/notification-hubs-push-notification-overview
