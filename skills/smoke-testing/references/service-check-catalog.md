# Service Check Catalog

Pick the checks that match what is deployed. Health and APIM checks are read-only. Data checks write test data: run them only for stores listed under "Allowed write scope: Phase 4 data tests" in `outputs/deployment/approval-record.md`; otherwise mark the data test SKIPPED.

## Blob Storage

```bash
# Upload a test blob
az storage blob upload \
  --account-name <storage-account> \
  --container-name <container> \
  --name smoke-test.txt \
  --data "smoke test $(date -u +%s)" \
  --auth-mode login

# Verify it exists
az storage blob show \
  --account-name <storage-account> \
  --container-name <container> \
  --name smoke-test.txt \
  --auth-mode login \
  --query name -o tsv

# Clean up
az storage blob delete \
  --account-name <storage-account> \
  --container-name <container> \
  --name smoke-test.txt \
  --auth-mode login
```

## Cosmos DB (NoSQL)

Documents are data-plane only: use `https://<account>.documents.azure.com`, never `management.azure.com`. The caller needs a Cosmos DB data-plane role (for example Cosmos DB Built-in Data Contributor). `smoke-test.sh` and `smoke-test.ps1` implement this with `--cosmos-*` / `-Cosmos*`.

```bash
ACCT=<cosmos-account>; DB=<database>; COLL=<container>
TOKEN=$(az account get-access-token --resource https://cosmos.azure.com --query accessToken -o tsv)
BASE="https://${ACCT}.documents.azure.com/dbs/${DB}/colls/${COLL}"
H=(-H "Authorization: type%3Daad%26ver%3D1.0%26sig%3D${TOKEN}" -H "x-ms-version: 2018-12-31"
   -H "x-ms-date: $(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S GMT')")
PK=$(curl -s "${H[@]}" "$BASE" | jq -r '.partitionKey.paths[0]' | sed 's#^/##')   # single-level key
ID="smoke-test-$(date +%s)"
curl -s -o /dev/null -w '%{http_code}\n' -X POST "${H[@]}" -H "Content-Type: application/json" \
  -H "x-ms-documentdb-partitionkey: [\"$ID\"]" -d "{\"id\":\"$ID\",\"$PK\":\"$ID\",\"ttl\":60}" "$BASE/docs"   # expect 201
curl -s -o /dev/null -w '%{http_code}\n' "${H[@]}" -H "x-ms-documentdb-partitionkey: [\"$ID\"]" "$BASE/docs/$ID"   # expect 200
curl -s -o /dev/null -w '%{http_code}\n' -X DELETE "${H[@]}" -H "x-ms-documentdb-partitionkey: [\"$ID\"]" "$BASE/docs/$ID"   # expect 204
```

## Azure SQL / PostgreSQL Flexible Server

```bash
# Verify connectivity (will prompt for password or use Azure AD)
psql "host=<server>.postgres.database.azure.com port=5432 dbname=<db> sslmode=require user=<admin>@<server>" \
  --command "SELECT 1 AS smoke_test;"

# For Azure SQL:
sqlcmd -S <server>.database.windows.net -d <db> -G -Q "SELECT 1 AS smoke_test"
```

## Azure Service Bus (Queue)

The caller needs Azure Service Bus Data Sender on the queue. PASS only on HTTP 201; any other status (401, 403, 404) is a FAIL.

```bash
SB_NAMESPACE=<namespace>; QUEUE=<queue-name>
TOKEN=$(az account get-access-token --resource https://servicebus.azure.net --query accessToken -o tsv)
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
  "https://${SB_NAMESPACE}.servicebus.windows.net/${QUEUE}/messages" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -H 'BrokerProperties: {"TimeToLive":60,"Label":"smoke-test"}' -d '{"smokeTest":true}')
[ "$CODE" = "201" ] || { echo "FAIL: Service Bus send returned $CODE"; exit 1; }
```

## Azure Managed Redis

ElastiCache migrates to Azure Managed Redis (Azure Cache for Redis Basic, Standard, and Premium retire on September 30, 2028). Endpoint: `<name>.<region>.redis.azure.net`, TLS port `10000`. Prefer Microsoft Entra authentication; use an access key only if the design keeps access keys enabled.

```bash
HOST=<redis-name>.<region>.redis.azure.net
redis-cli -h "$HOST" -p 10000 --tls --user <entra-object-id> \
  --pass "$(az account get-access-token --resource https://redis.azure.com --query accessToken -o tsv)" \
  SET smoke-test ok EX 60
redis-cli -h "$HOST" -p 10000 --tls --user <entra-object-id> \
  --pass "$(az account get-access-token --resource https://redis.azure.com --query accessToken -o tsv)" \
  GET smoke-test
```

Run from inside the VNet when the cache uses a private endpoint.

## Static Web Apps

```bash
URL="https://<app-name>.azurestaticapps.net"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$URL")
echo "Static Web App root: $STATUS"
[ "$STATUS" -eq 200 ] || exit 1

# Verify the root page serves real HTML content (not an error page)
BODY=$(curl -s "$URL")
echo "$BODY" | grep -qi "<html" || { echo "Root page did not return HTML"; exit 1; }
```

## Azure Functions: health and application routes

Every Function App generated in Phase 3b exposes anonymous `GET /api/health` returning HTTP 200 `{"status":"ok"}`. Anything else is a FAIL.

```bash
FUNC_HOST=$(az functionapp show --name <functionapp-name> --resource-group <compute-rg> \
  --query defaultHostName -o tsv)
curl -s -w '\n%{http_code}\n' "https://${FUNC_HOST}/api/health"   # expect {"status":"ok"} and 200
```

For the other routes listed in design-document section 6, call each one and fail on 5xx; 401 is acceptable for authenticated routes. Only call write routes (POST, PUT, DELETE) inside the approved Phase 4 data-test scope.

## API Management (APIM)

AWS API Gateway maps to Azure API Management fronting the Function App, so check the gateway route as well as the Function App directly. Read the gateway URL from the deployment outputs; keep the subscription key out of command lines.

```bash
APIM_GW="https://<apim-name>.azure-api.net"
CODE=$(curl -s -o /dev/null -w '%{http_code}' "${APIM_GW}/api/health" \
  ${APIM_SUBSCRIPTION_KEY:+-H "Ocp-Apim-Subscription-Key: $APIM_SUBSCRIPTION_KEY"})
[ "$CODE" = "200" ] || { echo "FAIL: APIM gateway returned $CODE"; exit 1; }
```

## Log Analytics — verify ingestion is working

```bash
WORKSPACE_ID=<workspace-id>
az monitor log-analytics query \
  --workspace "$WORKSPACE_ID" \
  --analytics-query "AzureActivity | take 5" \
  --output table
# Expect at least 1 row; empty result means no data is flowing
```
