---
name: smoke-testing
description: 'Verify a deployed Azure environment works: anonymous Function App GET /api/health (HTTP 200 {"status":"ok"}), API Management gateway health, managed identity, Key Vault access, and approved data-path checks for Blob Storage, Cosmos DB, and Service Bus, using smoke-test.sh or smoke-test.ps1. Use when: confirming a Phase 3d deployment, running Phase 4 smoke tests, or checking endpoints after a redeploy.'
---

# Smoke Testing Skill

## Purpose

Confirm a deployed environment works end to end against the real resources, not just the templates.

## When to Use

After Phase 3d reports `Status: Succeeded` in `outputs/deployment/deployment-log.md`: the deployer checks health right after code deployment, and Phase 4 runs the full script.

## Approval Gate

Health, identity, Key Vault, and Log Analytics checks are read-only. Blob, Cosmos DB, and Service Bus checks write test data, so pass their flags only for stores listed under "Allowed write scope: Phase 4 data tests" in `outputs/deployment/approval-record.md`. With no approved store, run read-only checks and report the end-to-end data test as `SKIPPED`, never `PASSED`.

## Inputs

| Source | Values |
|---|---|
| `outputs/deployment/deployment-log.md` | Compute resource group (`resourceGroupName` output of the compute group), Function App name and host, APIM gateway URL, Key Vault name |
| `outputs/deployment/approval-record.md` | Data stores approved for write and read-back tests |
| `outputs/azure-architecture-output/design-document.md` | Expected HTTP routes and data services |

Resource groups follow `rg-<workload>-<group>-<env>-<regionAbbr>` and are always read from deployment outputs, never guessed:

```bash
az deployment sub show --name <deployment-name> --query properties.outputs -o json
```

## Process

1. Function App health: anonymous `GET https://<host>/api/health` must return HTTP 200 with body `{"status":"ok"}`. Any other status, including 401 or 404, is a FAIL (Phase 3b must ship this route).
2. API Management (default target for AWS API Gateway): `GET <gateway-url>/api/health` must return HTTP 200. If the API requires a subscription key, put it in `APIM_SUBSCRIPTION_KEY`; a 401 without a key is a FAIL.
3. Managed identity: the Function App has a system-assigned `principalId`.
4. Key Vault: the `TestSecret` secret resolves.
5. Approved data checks only (see [references/service-check-catalog.md](references/service-check-catalog.md)):
   * Blob Storage: upload, read back, delete.
   * Cosmos DB for NoSQL: data-plane create, read, delete against `https://<account>.documents.azure.com` with a Microsoft Entra token (needs a Cosmos DB data-plane role such as Built-in Data Contributor). The management endpoint has no document operations.
   * Service Bus queue: send one message with a 60 s time-to-live and Label `smoke-test`; PASS only on HTTP 201.
6. Log Analytics ingestion: at least one row (allow 5 to 10 minutes after first deployment).
7. The script writes `outputs/deployment-validation/smoke-test-report.md` (`## Status: PASSED` or `## Status: FAILED`); Phase 4 summarizes it in `outputs/validation-report.md`.

## Rules

* Never mark a smoke test passed on 5xx, or when the health route is missing.
* Never write test data outside the approved Phase 4 data-test scope; clean up every record the test creates.
* Run the checks that match the deployed services; do not run Blob checks for a Cosmos-only workload.
* Test from inside the VNet when data services use private endpoints.

## Outputs

* `outputs/deployment-validation/smoke-test-report.md`: status line plus one row per check.

## Scripts

| Script | Purpose |
|---|---|
| `scripts/smoke-test.sh` | Bash (preferred on macOS, Linux, WSL; needs `az`, `curl`, `jq`). Flags in `--kebab-case` |
| `scripts/smoke-test.ps1` | PowerShell 7+ equivalent. Parameters in `-PascalCase` |

```bash
bash skills/smoke-testing/scripts/smoke-test.sh \
  --resource-group <compute-rg> --environment dev \
  --function-app-name <function-app> --key-vault-name <key-vault> \
  --apim-gateway-url https://<apim-name>.azure-api.net \
  [--cosmos-account-name <acct> --cosmos-database <db> --cosmos-container <coll>] \
  [--service-bus-namespace <ns> --service-bus-queue-name <queue>] \
  [--storage-account-name <st> --storage-container-name <container>]
```

```powershell
./skills/smoke-testing/scripts/smoke-test.ps1 -ResourceGroup <compute-rg> -Environment dev `
  -FunctionAppName <function-app> -KeyVaultName <key-vault> `
  -ApimGatewayUrl https://<apim-name>.azure-api.net
```

Both exit 1 when any check fails.

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure CLI reference index | https://learn.microsoft.com/en-us/cli/azure/reference-index |
| `az functionapp` CLI reference | https://learn.microsoft.com/en-us/cli/azure/functionapp |
| `az containerapp` CLI reference | https://learn.microsoft.com/en-us/cli/azure/containerapp |
| `az storage blob` CLI reference | https://learn.microsoft.com/en-us/cli/azure/storage/blob |
| `az cosmosdb` CLI reference | https://learn.microsoft.com/en-us/cli/azure/cosmosdb |
| `az keyvault secret` CLI reference | https://learn.microsoft.com/en-us/cli/azure/keyvault/secret |
| `az servicebus` CLI reference | https://learn.microsoft.com/en-us/cli/azure/servicebus |
| `az monitor log-analytics query` | https://learn.microsoft.com/en-us/cli/azure/monitor/log-analytics#az-monitor-log-analytics-query |
| Azure Functions monitoring overview | https://learn.microsoft.com/en-us/azure/azure-functions/monitor-functions |
| Managed Identity verification | https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/how-to-use-vm-token |
| Azure Static Web Apps deployment | https://learn.microsoft.com/en-us/azure/static-web-apps/deploy-web-framework |
| Application Insights availability tests | https://learn.microsoft.com/en-us/azure/azure-monitor/app/availability-overview |

| Cosmos DB REST: create a document | https://learn.microsoft.com/rest/api/cosmos-db/create-a-document |
| Cosmos DB data-plane RBAC (Entra) | https://learn.microsoft.com/azure/cosmos-db/nosql/security/how-to-grant-data-plane-role-based-access |
| Service Bus REST: send message | https://learn.microsoft.com/rest/api/servicebus/send-message-to-queue |
| API Management gateway | https://learn.microsoft.com/azure/api-management/api-management-gateways-overview |

---

## Runtime Detection

This skill supports both Bash and PowerShell. Use the following detection order:

| Priority | Runtime | Condition | Script |
|---|---|---|---|
| 1 (preferred) | Bash | `az`, `curl`, and `jq` available on PATH | `scripts/smoke-test.sh` |
| 2 | PowerShell 7+ | `pwsh` available on PATH | `scripts/smoke-test.ps1` |
| 3 | Windows PowerShell 5.1 | not supported | the script needs PowerShell 7 (`-SkipHttpErrorCheck`) |

```bash
if command -v jq &>/dev/null && command -v curl &>/dev/null; then
  bash skills/smoke-testing/scripts/smoke-test.sh "$@"
elif command -v pwsh &>/dev/null; then
  pwsh -File skills/smoke-testing/scripts/smoke-test.ps1 # same options in -PascalCase
else
  echo "ERROR: requires Bash with curl and jq, or PowerShell 7+ (pwsh)"; exit 1
fi
```
