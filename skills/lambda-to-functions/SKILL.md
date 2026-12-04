---
name: lambda-to-functions
description: 'Rewrite AWS Lambda handlers as Azure Functions (Python v2 programming model, partial Node.js path) with runtime routing, a GET /api/health route, and a trigger catalog covering API Gateway behind API Management, Timer, Blob, Service Bus, Cosmos DB change feed, Event Grid, Event Hubs, Durable Functions, SignalR, and Cognito triggers. Use when: running Phase 3b, converting a Lambda function or event source mapping, choosing the Azure Functions Python version, or deciding whether a Lambda runtime is automated or manual. DO NOT USE FOR: replacing boto3 or @aws-sdk client calls with Azure SDK clients, SDK package mapping, or scanning for residual AWS SDK usage (use sdk-migration).'
---


# Lambda-to-Functions Skill

## Purpose

Rewrite each AWS Lambda function as an Azure Function with the correct trigger, binding, handler signature, and response shape, while preserving 100% of the original business logic.

## When to Use

For every Lambda function listed in `design-document.md` Section 6. Not covered here: ECS, Fargate, EKS, and App Runner workloads (use `containers-to-aca-aks`), and Step Functions state machine definitions (use `step-functions-to-durable-functions`).

## Inputs

| Path | Why it matters |
|---|---|
| `source-app/app-code/lambda/` | Source Lambda handlers containing the business logic to preserve |
| `outputs/azure-architecture-output/design-document.md` | Section 6 specifies the target trigger type, auth pattern, Python version, and environment variable names per function |
| `outputs/aws-migration-artifacts/aws-inventory.json` | Lambda `runtime`, event source mappings, and trigger configuration for each function |

## Runtime Routing

Route every function by its Lambda `runtime` before rewriting anything:

| Lambda runtime | Path | What to do |
|---|---|---|
| `python3.x` | Full | Rewrite with this skill and `sdk-migration` (Python mappings) |
| `nodejs*` | Partial | Rewrite with the Node.js v4 programming model (`@azure/functions`, `app.http`, `app.storageBlob`, and so on) and `sdk-migration` Node.js mappings; mark every function "needs human review" in `README.md` because the trigger catalog code samples are Python |
| `java*` | Manual | Do not rewrite. List it in `README.md` and the task plan; the manual checklist may use `sdk-migration/references/java-sdk-mappings.md` for SDK replacements |
| `dotnet*`, `go1.x`, `ruby*`, `provided*` (custom runtime) | Manual | Do not rewrite. Note the Azure option (.NET isolated worker, Go on Flex Consumption, or a custom handler) in `README.md` |

One Function App runs one language. If a workload mixes Python and Node.js functions and design-document Section 6 does not define a second Function App, record an open question instead of mixing runtimes in `outputs/azure-functions/`.

## Python Version Rule

- Target a GA Azure Functions Python version that is at least the Lambda runtime version. At review time (December 2026) GA versions are 3.11, 3.12, 3.13, and 3.14; 3.15 is preview ([supported languages](https://learn.microsoft.com/azure/azure-functions/supported-languages)). Re-check that page at generation time.
- Default to 3.12 when the Lambda runtime is older or the design document is silent.
- Linux Consumption stops at 3.12. Versions above 3.12 require the Flex Consumption plan (or Premium/Dedicated); record the plan choice in design-document Section 6.
- Never target 3.10 or older; they are not supported. Use the same version in `.python-version`, the local virtual environment, and the workflow `setup-python` step.

## Process

1. Read the original Lambda handler from `source-app/app-code/lambda/<function>/` and its runtime from `aws-inventory.json`; apply Runtime Routing.
2. Read `outputs/azure-architecture-output/design-document.md` Section 6 for the target trigger type and Python version.
3. Apply the trigger mapping from the catalog.
4. Replace the Lambda handler body with the Azure equivalent, preserving all business logic. Put each function's code in a blueprint module `outputs/azure-functions/functions/<function_name>.py` and register every blueprint in `outputs/azure-functions/function_app.py`.
5. Add the health route (below) to `function_app.py`.
6. Update `outputs/azure-functions/requirements.txt` with Azure SDK packages.
7. Ensure `outputs/azure-functions/host.json` exists with extension bundle `[4.*, 5.0.0)`.

## Health Endpoint (required)

Every generated Function App exposes anonymous `GET /api/health` returning HTTP 200 JSON `{"status":"ok"}`. Smoke tests and the deployer call it.

```python
@app.route(route="health", methods=["GET"], auth_level=func.AuthLevel.ANONYMOUS)
def health(req: func.HttpRequest) -> func.HttpResponse:
    return func.HttpResponse('{"status":"ok"}', status_code=200, mimetype="application/json")
```

Node.js equivalent: `app.http('health', { route: 'health', methods: ['GET'], authLevel: 'anonymous', handler: async () => ({ status: 200, jsonBody: { status: 'ok' } }) });`

## Complete Trigger Mapping Catalog

See [references/trigger-mapping-catalog.md](references/trigger-mapping-catalog.md) for the full per-trigger-type mapping (API Gateway behind API Management, Timer, Blob, Service Bus, Cosmos DB change feed, SNS by scenario, Event Hubs, Durable Functions, SignalR, Cognito triggers), plus the required `host.json`, base `requirements.txt`, and additional-package table by trigger type.

## Rules

- **Never import boto3 in output files.**
- **Always use `DefaultAzureCredential`** for downstream service access — see `skills/azure-auth-patterns/SKILL.md`.
- **Always use `os.environ["VAR_NAME"]`** for environment variables — same pattern as Lambda, different variable names.
- **Never use `context.log()` or Lambda `print()` for logging** — use `logging.getLogger(__name__).info(...)`.
- Follow the Python Version Rule above; never pin an unsupported version.
- Always include the anonymous `GET /api/health` route.
- **Never modify files in `source-app/`** — read only.
- **Preserve 100% of business logic** — only the trigger/response/SDK patterns change.

## Outputs

- `outputs/azure-functions/function_app.py` registering one blueprint per function from `outputs/azure-functions/functions/`, plus the health route; syntactically valid Python, no boto3 imports
- `outputs/azure-functions/README.md` listing manual-runtime functions, API routes for APIM, and open questions
- `outputs/azure-functions/requirements.txt` — includes `azure-functions` and all Azure SDK packages
- `outputs/azure-functions/host.json` — valid JSON with extensionBundle version 4.x

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Functions Python developer guide | https://learn.microsoft.com/en-us/azure/azure-functions/functions-reference-python |
| Azure Functions v2 Python model | https://learn.microsoft.com/en-us/azure/azure-functions/functions-reference-python?tabs=get-started%2Casgi%2Capplication-level&pivots=python-mode-decorators |
| Azure Functions triggers and bindings | https://learn.microsoft.com/en-us/azure/azure-functions/functions-triggers-bindings |
| HTTP trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-http-webhook-trigger |
| Timer trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-timer |
| Blob trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-storage-blob-trigger |
| Service Bus trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-service-bus-trigger |
| Cosmos DB trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-cosmosdb-v2-trigger |
| Event Grid trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-event-grid-trigger |
| Event Hubs trigger reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-event-hubs-trigger |
| Durable Functions overview | https://learn.microsoft.com/en-us/azure/azure-functions/durable/durable-functions-overview |
| SignalR Service bindings | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-signalr-service |
| Azure Functions CRON expression syntax | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-timer#ncrontab-expressions |
| host.json reference | https://learn.microsoft.com/en-us/azure/azure-functions/functions-host-json |
| Extension bundle versions | https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-register#extension-bundles |
| Supported Python versions | https://learn.microsoft.com/en-us/azure/azure-functions/supported-languages#languages-by-runtime-version |
| Flex Consumption plan | https://learn.microsoft.com/azure/azure-functions/flex-consumption-plan |
| Azure Functions Node.js developer guide (v4 model) | https://learn.microsoft.com/azure/azure-functions/functions-reference-node |
| API Management `validate-jwt` policy | https://learn.microsoft.com/azure/api-management/validate-jwt-policy |
| Import a Function App into API Management | https://learn.microsoft.com/azure/api-management/import-function-app-as-api |
| Microsoft Entra External ID overview | https://learn.microsoft.com/entra/external-id/customers/overview-customers-ciam |
| Azure Durable Functions — Python | https://learn.microsoft.com/en-us/azure/azure-functions/durable/quickstart-python-vscode |

### AWS Documentation

| Topic | Link |
|---|---|
| AWS Lambda Python developer guide | https://docs.aws.amazon.com/lambda/latest/dg/lambda-python.html |
| Lambda event source mappings | https://docs.aws.amazon.com/lambda/latest/dg/invocation-eventsourcemapping.html |
| Lambda triggers — full list | https://docs.aws.amazon.com/lambda/latest/dg/lambda-services.html |
| AWS Step Functions developer guide | https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html |
| Amazon Cognito triggers | https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-identity-pools-working-with-aws-lambda-triggers.html |

### Best Practices

- Pin the Python version once: write the chosen GA version to `.python-version` and reuse it in the workflow; check the supported-languages page for end-of-support dates (3.11 ends October 2027).
- **CRON is 6-part in Azure, 5-part in AWS:** AWS `rate(5 minutes)` = Azure `0 */5 * * * *` (6 fields, leading seconds). Missing the seconds field causes a silent schedule misfire.
- Cognito triggers have no Azure Functions equivalent trigger: move that logic to Microsoft Entra External ID custom authentication extensions or MSAL middleware. Cognito authorizers on API Gateway become API Management `validate-jwt` policies against the Entra External ID issuer.
- **Extension bundles must be v4.x** — v3.x does not support the v2 Python programming model decorator syntax.

