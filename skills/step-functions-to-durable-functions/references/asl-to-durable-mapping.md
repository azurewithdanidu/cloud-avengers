# ASL to Durable Functions Mapping

Verified against Microsoft Learn and the `azure-functions-durable` Python SDK source on 2026-12-04.

## Target Rules (first match wins)

| # | Condition | Target |
|---|---|---|
| 1 | Most states call SaaS or Microsoft 365 connectors, or business users must edit the workflow visually | Azure Logic Apps Standard (single-tenant) |
| 2 | Express workflow, no Wait, Map, or callback states, very high volume, and the chain is short | Plain functions chained by Service Bus queues (record the reason) |
| 3 | Anything else (Lambda Task states, Choice, Parallel, Map, Wait, callbacks, long-running) | Durable Functions, Python v2 model, in the migrated Function App |

Durable Functions backend: Azure Storage (default, uses the Function App's storage account) or Durable Task Scheduler (Microsoft's recommended backend; schedulers have Consumption and Dedicated SKUs). On the Flex Consumption plan only Azure Storage and Durable Task Scheduler are supported. Durable Task Scheduler has no AVM module at review time; choosing it requires a documented AVM exception.

## State Mapping

| ASL construct | Durable Functions (Python) |
|---|---|
| `Task` with `arn:aws:states:::lambda:invoke` | `yield context.call_activity("<activity>", payload)` |
| `Task` with `Retry` | `yield context.call_activity_with_retry("<activity>", df.RetryOptions(first_retry_interval_in_milliseconds=<ms>, max_number_of_attempts=<n>), payload)` |
| `Task` with `TimeoutSeconds` | `task_any([activity_task, context.create_timer(deadline)])`; if the timer wins, raise the timeout path |
| `Task` with `.waitForTaskToken` | Activity sends the instance ID (in place of the task token) to the external party; orchestrator `yield context.wait_for_external_event("<event>")`; the callback calls `client.raise_event(instance_id, "<event>", data)` |
| `Task` with `.sync` service integration (ECS, Glue, Batch, nested Step Functions) | Activity starts the Azure job; orchestrator polls with a durable timer loop, or `call_sub_orchestrator` for nested state machines |
| `Task` calling an AWS service (SQS, SNS, DynamoDB, S3) | Activity that uses the Azure SDK equivalent (see `sdk-migration`) |
| `Choice` | Python `if` / `elif` / `else` on the state data |
| `Parallel` | Build a list of tasks per branch; `results = yield context.task_all(tasks)` |
| `Map` (inline) | Fan out: one activity task per item, `yield context.task_all(tasks)`; enforce `MaxConcurrency` by batching |
| `Map` (distributed, S3 item source) | Activity lists items; fan out in batches with sub-orchestrations; use `continue_as_new` for very large sets |
| `Wait` (`Seconds`, `Timestamp`, `SecondsPath`) | `yield context.create_timer(context.current_utc_datetime + timedelta(seconds=n))` or a parsed timestamp |
| `Pass` (`Result`, `Parameters`) | Plain Python assignment |
| `Succeed` | `return output` |
| `Fail` (`Error`, `Cause`) | `raise Exception(f"<Error>: <Cause>")` |
| `Catch` (`ErrorEquals`, `Next`, `ResultPath`) | `try:` around the `yield`, `except Exception as err:` then the catch branch |
| `InputPath`, `OutputPath`, `ResultPath`, `ResultSelector` | Explicit dict manipulation in the orchestrator |
| Intrinsic functions (`States.Format`, `States.Array`, `States.UUID`) | Python equivalents; `States.UUID` becomes `context.new_uuid()` |
| Execution name (idempotency) | `instance_id` passed to `client.start_new(...)` |
| `StartExecution` from EventBridge, API Gateway, or SDK | Client function with `@app.durable_client_input(client_name="client")` and `await client.start_new("<orchestrator>", instance_id, payload)` |
| `DescribeExecution`, `StopExecution` | `client.get_status(...)`, `client.terminate(...)`; HTTP starters return `client.create_check_status_response(req, instance_id)` |

## Code Skeleton (Python v2 model)

```python
import azure.functions as func
import azure.durable_functions as df
from datetime import timedelta

app = df.DFApp(http_auth_level=func.AuthLevel.FUNCTION)

@app.route(route="orchestrations/<orchestrator>")
@app.durable_client_input(client_name="client")
async def start(req: func.HttpRequest, client) -> func.HttpResponse:
    instance_id = await client.start_new("process_order", None, req.get_json())
    return client.create_check_status_response(req, instance_id)

@app.orchestration_trigger(context_name="context")
def process_order(context: df.DurableOrchestrationContext):
    order = context.get_input()
    retry = df.RetryOptions(first_retry_interval_in_milliseconds=2000, max_number_of_attempts=3)
    try:
        validated = yield context.call_activity_with_retry("validate_order", retry, order)
    except Exception:
        yield context.call_activity("notify_failure", order)
        raise
    if validated["priority"] == "high":                      # Choice
        results = yield context.task_all([                   # Parallel
            context.call_activity("reserve_stock", validated),
            context.call_activity("charge_payment", validated),
        ])
    else:
        yield context.create_timer(context.current_utc_datetime + timedelta(minutes=5))  # Wait
        results = [(yield context.call_activity("reserve_stock", validated))]
    return {"order_id": validated["id"], "results": results}

@app.activity_trigger(input_name="order")
def validate_order(order: dict) -> dict:
    return order
```

Add `azure-functions-durable` to `requirements.txt`. The route placeholder and function names are examples; derive them from the state machine.

## Pitfalls

- Step Functions Standard history is limited to 25,000 events; Durable orchestrations have no hard cap but replay cost grows with history, so long loops still need `continue_as_new`.
- Python `RetryOptions` exposes only the first interval and attempt count; ASL `BackoffRate`, `MaxDelaySeconds`, and `JitterStrategy` need a manual retry loop.
- Activity inputs and outputs are JSON-serialized and stored in history; keep payloads small and pass blob references for large data (Step Functions has a 256 KB payload limit; keep the same discipline).
- Express workflows are at-least-once; Standard workflows are exactly-once per execution. Durable activities are at-least-once, so activities must be idempotent.
- Orchestrator code changes break in-flight instances; drain or version orchestrations before deploying changes.
- Logic Apps Consumption (multi-tenant) and Standard (single-tenant) differ in hosting, networking, and Bicep resources; prefer Standard for VNet integration and local development.

## Sources

- Compute comparison (Step Functions to Durable Functions or Logic Apps): https://learn.microsoft.com/azure/architecture/aws-professional/compute
- Durable Functions overview: https://learn.microsoft.com/azure/azure-functions/durable/durable-functions-overview
- Durable Functions bindings: https://learn.microsoft.com/azure/azure-functions/durable/durable-functions-bindings
- Python quickstart: https://learn.microsoft.com/azure/azure-functions/durable/quickstart-python-vscode
- Durable Task Scheduler: https://learn.microsoft.com/azure/azure-functions/durable/durable-task-scheduler/durable-task-scheduler
- Flex Consumption plan (Durable Functions storage providers): https://learn.microsoft.com/azure/azure-functions/flex-consumption-plan
- Logic Apps overview: https://learn.microsoft.com/azure/logic-apps/logic-apps-overview
- Logic Apps Standard vs Consumption: https://learn.microsoft.com/azure/logic-apps/single-tenant-overview-compare
- SDK source: https://github.com/Azure/azure-functions-durable-python
