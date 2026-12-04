---
name: step-functions-to-durable-functions
description: 'Convert AWS Step Functions state machines (Amazon States Language) to Azure Durable Functions orchestrations in Python, or to Azure Logic Apps when the workflow is connector-driven: map Task, Choice, Parallel, Map, Wait, Pass, Succeed, Fail, Retry, Catch, and callback-token patterns, plus how executions are started. Use when the inventory or template contains AWS::StepFunctions::StateMachine or ASL definition files, when designing workflow orchestration in Phase 2, or when generating orchestrator code in Phase 3b.'
---

# Step Functions to Durable Functions Skill

## Purpose

Turn each Step Functions state machine into an equivalent, deterministic Durable Functions orchestrator (or a Logic Apps workflow when that fits better), so orchestration logic is migrated rather than left as a design note.

## When to Use

- `aws-inventory.json` or `template.yaml` contains `AWS::StepFunctions::StateMachine` or `AWS::Serverless::StateMachine`, or the source contains `*.asl.json` files
- Phase 2 must choose Durable Functions or Logic Apps per state machine
- Phase 3b must generate orchestrator, activity, and starter functions
- Not for single Lambda handlers (use `lambda-to-functions`) or event routing without workflow state (use `eventing-and-messaging`)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Chooses Durable Functions or Logic Apps; records the storage backend and hosting plan |
| `code-refactor` | 3b | Generates the Python orchestrator, activities, and starter in `outputs/azure-functions/` |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | State machines, type (`STANDARD` or `EXPRESS`), definitions, IAM role |
| `source-app/` (read-only) | ASL JSON or `DefinitionSubstitutions`, Lambda handlers used by Task states |
| `outputs/azure-architecture-output/design-document.md` | Phase 3b only: chosen target and backend |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup for `AWS::StepFunctions::StateMachine` and each Task integration |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `design-document.md`, `service-mapping.md` in `outputs/azure-architecture-output/` | Per state machine: target, reason, start trigger, backend, timeouts |
| 3b | `outputs/azure-functions/function_app.py` registering a durable blueprint from `outputs/azure-functions/functions/<state-machine>.py` | Orchestrator, activities, client starter; `azure-functions-durable` in `outputs/azure-functions/requirements.txt` |
| 3b | `outputs/azure-functions/tests/` | Unit tests for activities and orchestrator branching |

## Procedure

1. Look up the type and each Task integration (`arn:aws:states:::lambda:invoke`, `sqs:sendMessage`, `dynamodb:putItem`, `ecs:runTask.sync`):
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::StepFunctions::StateMachine
   ```
   PowerShell: `lookup-service.ps1 -ResourceType AWS::StepFunctions::StateMachine`. Unknown integrations go to the manual-migration checklist.
2. Choose the target with the rules in [references/asl-to-durable-mapping.md](references/asl-to-durable-mapping.md). Default: Durable Functions (Python v2 programming model) in the same Function App as the migrated Lambdas.
3. Parse the ASL definition. Build a state table: name, type, next, retry, catch, timeout.
4. Map each state with the state mapping table. Lambda Task states become activities that reuse the code migrated by `lambda-to-functions`.
5. Map service integrations to activities that call Azure SDKs with `DefaultAzureCredential` (see `sdk-migration`).
6. Map the start trigger (EventBridge rule, API Gateway, SDK `StartExecution`) to a client function with `durable_client_input` and `client.start_new(...)`.
7. Keep the orchestrator deterministic (rules below). Add unit tests that drive the orchestrator generator with mocked activity results.
8. Record the storage backend: Azure Storage (default, no extra resource) or Durable Task Scheduler (recommended by Microsoft for new apps; no AVM module at review time, so it needs a documented AVM exception in the design).

## Rules

- Orchestrator code must be deterministic: no `datetime.now()`, random values, network, or file I/O in the orchestrator; use `context.current_utc_datetime` and `context.new_uuid()`, and put all I/O in activities.
- Every `yield` target is an activity, timer, sub-orchestration, or external event; never call Azure SDKs from the orchestrator.
- Preserve retry and catch semantics; when Python `RetryOptions` cannot express them (backoff rate, max delay, jitter), implement an explicit retry loop with durable timers.
- Long-running or unbounded loops use `context.continue_as_new(...)` to bound history.
- Express workflows with sub-second, very high volume and no need for state are better as plain functions chained by Service Bus; record that decision instead of forcing Durable Functions.

## References

- [references/asl-to-durable-mapping.md](references/asl-to-durable-mapping.md): target rules, state mapping, code skeleton, pitfalls, sources
