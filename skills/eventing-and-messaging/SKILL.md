---
name: eventing-and-messaging
description: 'Map AWS messaging and eventing to Azure with delivery semantics preserved: SQS to Service Bus queues or Queue Storage, SNS to Service Bus topics or Event Grid, EventBridge to Event Grid, Kinesis Data Streams and MSK to Event Hubs (Kafka endpoint), Amazon MQ to Service Bus, including ordering, dead-lettering, filters, retries, triggers, and RBAC. Use when the inventory contains AWS::SQS::*, AWS::SNS::*, AWS::Events::*, AWS::Kinesis::*, AWS::MSK::*, or AWS::AmazonMQ::* resources or Lambda event source mappings, when designing messaging in Phase 2, or when generating messaging Bicep or trigger code in Phase 3a and 3b.'
---

# Eventing and Messaging Skill

## Purpose

Pick the Azure messaging service per AWS queue, topic, bus, or stream by the semantics the workload depends on (ordering, exactly-once processing, fan-out, replay, protocol), and translate the configuration and the consuming code so behavior does not silently change.

## When to Use

- The inventory contains SQS queues, SNS topics or subscriptions, EventBridge buses, rules, or pipes, Kinesis streams, MSK clusters, or Amazon MQ brokers
- A Lambda function has an event source mapping (SQS, Kinesis, DynamoDB Streams, MSK) or an SNS or EventBridge trigger
- Phase 2 designs messaging; Phase 3a emits namespaces and topics; Phase 3b rewrites producers and triggers
- Not for workflow state (use `step-functions-to-durable-functions`) or bulk data copy (use `data-migration`; messaging backlogs are drained, not copied)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Chooses the service and tier per entity; records semantics and dead-letter design |
| `iac-transformation` | 3a | Emits Service Bus, Event Grid, and Event Hubs AVM modules, subscriptions, and RBAC |
| `code-refactor` | 3b | Rewrites producers (SDK) and consumers (Functions triggers) |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | Queue attributes (FIFO, visibility timeout, retention, redrive), topic subscriptions and filter policies, rules and targets, shard counts |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Producers and consumers per entity |
| `outputs/azure-architecture-output/design-document.md` | Phase 3a and 3b: chosen services |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup (`azure_target`, `avm_module`, `tier`) |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `design-document.md`, `service-mapping.md` in `outputs/azure-architecture-output/` | One row per entity: AWS source, Azure entity, tier, ordering, DLQ, retention, filters, consumers |
| 3a | `outputs/bicep-templates/main.<group>.bicep`, `parameters/<env>/<group>.bicepparam` | Namespaces, queues, topics, subscriptions with rules, Event Grid subscriptions, Event Hubs, RBAC |
| 3b | `outputs/azure-functions/` | Triggers and producers using identity-based connections |

## Procedure

1. Look up each messaging type:
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::SQS::Queue
   ```
   PowerShell: `lookup-service.ps1 -ResourceType AWS::SQS::Queue`. Exit code 3 routes the resource to the manual-migration checklist.
2. Choose the Azure service per entity with the decision rules in [references/messaging-mapping.md](references/messaging-mapping.md).
3. Translate attributes with the attribute tables (visibility timeout to lock duration, `maxReceiveCount` to max delivery count, FIFO to sessions, filter policies to subscription rules).
4. Choose tiers: Service Bus Standard by default, Premium when the design needs private endpoints, JMS 2.0, large messages, or predictable isolation; Event Hubs Standard or above when Kafka is required.
5. Map Lambda event source settings to Functions trigger settings (batch size, retry, checkpointing) using the trigger table.
6. Grant data-plane RBAC to the consuming and producing identities (`Azure Service Bus Data Receiver` and `Data Sender`, `Azure Event Hubs Data Receiver` and `Data Sender`, `EventGrid Data Sender`) through `azure-auth-patterns`. Use identity-based connections (`<CONNECTION>__fullyQualifiedNamespace`), not connection strings.
7. Plan cutover: stop producers, drain AWS queues and streams to empty, then switch consumers; or bridge temporarily (messaging bridge pattern) and record it.

## Rules

- Preserve semantics explicitly: if a FIFO queue, exactly-once processing, ordering per key, or replay was used, the design must state how Azure preserves it, or flag the gap.
- Every queue or subscription has a dead-letter path and an alert on dead-letter count.
- Consumers must be idempotent; Service Bus, Event Grid, and Event Hubs deliver at least once.
- No connection strings or SAS keys in app settings or code; disable local auth on namespaces where supported.
- SNS SMS and email have no messaging equivalent: route them to the manual-migration checklist (Microsoft 365 High Volume Email for internal recipients, or a specialized communications provider from Azure Marketplace). Never target Azure Communication Services, which is retiring. SNS mobile push maps to Azure Notification Hubs.

## References

- [references/messaging-mapping.md](references/messaging-mapping.md): decision rules, attribute and trigger mapping, AVM modules, pitfalls, sources
