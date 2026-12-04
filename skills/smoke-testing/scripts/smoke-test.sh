#!/usr/bin/env bash
# Post-deployment smoke tests for a migrated Azure environment.
# Usage: smoke-test.sh --resource-group <compute-rg> --environment <dev|staging|prod> \
#          --function-app-name <name> --key-vault-name <name> \
#          [--apim-gateway-url <https://name.azure-api.net>] [--apim-health-path <path>] \
#          [--storage-account-name <name>] [--storage-container-name <name>] \
#          [--cosmos-account-name <name> --cosmos-database <db> --cosmos-container <coll>] \
#          [--service-bus-namespace <name> --service-bus-queue-name <queue>] \
#          [--log-analytics-workspace-id <id>] [--subscription <id>]
#
# --resource-group is the resource group that holds the Function App (read it from the
# compute group's deployment output `resourceGroupName`; never guess it).
# The APIM subscription key, when the health API requires one, is read from the
# APIM_SUBSCRIPTION_KEY environment variable so it never appears in process arguments.
#
# Data-writing checks (Blob, Cosmos DB, Service Bus) run only when their flags are passed;
# pass them only inside the write scope of outputs/deployment/approval-record.md.
#
# Outputs: outputs/deployment-validation/smoke-test-report.md
# Exits 1 if any check fails.

set -euo pipefail

RESOURCE_GROUP=""
ENVIRONMENT=""
FUNCTION_APP_NAME=""
KEY_VAULT_NAME=""
STORAGE_ACCOUNT_NAME=""
STORAGE_CONTAINER_NAME="uploads"
COSMOS_ACCOUNT_NAME=""
COSMOS_DATABASE=""
COSMOS_CONTAINER=""
SERVICE_BUS_NAMESPACE=""
SERVICE_BUS_QUEUE_NAME=""
LOG_ANALYTICS_WORKSPACE_ID=""
SUBSCRIPTION=""
APIM_GATEWAY_URL=""
APIM_HEALTH_PATH="api/health"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --resource-group)              RESOURCE_GROUP="$2";             shift 2 ;;
    --environment)                 ENVIRONMENT="$2";                shift 2 ;;
    --function-app-name)           FUNCTION_APP_NAME="$2";          shift 2 ;;
    --key-vault-name)              KEY_VAULT_NAME="$2";             shift 2 ;;
    --storage-account-name)        STORAGE_ACCOUNT_NAME="$2";       shift 2 ;;
    --storage-container-name)      STORAGE_CONTAINER_NAME="$2";     shift 2 ;;
    --cosmos-account-name)         COSMOS_ACCOUNT_NAME="$2";        shift 2 ;;
    --cosmos-database)             COSMOS_DATABASE="$2";            shift 2 ;;
    --cosmos-container)            COSMOS_CONTAINER="$2";           shift 2 ;;
    --service-bus-namespace)       SERVICE_BUS_NAMESPACE="$2";      shift 2 ;;
    --service-bus-queue-name)      SERVICE_BUS_QUEUE_NAME="$2";     shift 2 ;;
    --log-analytics-workspace-id)  LOG_ANALYTICS_WORKSPACE_ID="$2"; shift 2 ;;
    --subscription)                SUBSCRIPTION="$2";               shift 2 ;;
    --apim-gateway-url)            APIM_GATEWAY_URL="$2";           shift 2 ;;
    --apim-health-path)            APIM_HEALTH_PATH="$2";           shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

[[ -z "$RESOURCE_GROUP" ]]    && { echo "ERROR: --resource-group is required";    exit 1; }
[[ -z "$ENVIRONMENT" ]]       && { echo "ERROR: --environment is required";       exit 1; }
[[ -z "$FUNCTION_APP_NAME" ]] && { echo "ERROR: --function-app-name is required"; exit 1; }
[[ -z "$KEY_VAULT_NAME" ]]    && { echo "ERROR: --key-vault-name is required";    exit 1; }

SUB_ARGS=()
[[ -n "$SUBSCRIPTION" ]] && SUB_ARGS=(--subscription "$SUBSCRIPTION")

OUT_DIR="outputs/deployment-validation"
REPORT_FILE="$OUT_DIR/smoke-test-report.md"
mkdir -p "$OUT_DIR"

PASSED=0
FAILED=0
declare -a ROWS=()

add_row() {
  local check="$1" result="$2" details="$3"
  ROWS+=("| $check | $result | $details |")
  if [[ "$result" == "PASS" ]]; then
    echo "  [PASS] $check: $details"; PASSED=$((PASSED + 1))
  else
    echo "  [FAIL] $check: $details"; FAILED=$((FAILED + 1))
  fi
}

# http_request METHOD URL [BODY] [-H header]...
# Prints the response body, a newline, then the HTTP status code ("000" on transport error).
http_request() {
  local method="$1" url="$2" body="${3:-}"
  shift 3 || shift $#
  local args=(-s --max-time 30 -X "$method" -w $'\n%{http_code}')
  [[ -n "$body" ]] && args+=(-d "$body")
  curl "${args[@]}" "$@" "$url" 2>/dev/null || printf '\n000'
}

status_of() { printf '%s' "$1" | tail -n 1; }
body_of()   { printf '%s' "$1" | sed '$d'; }

echo ""
echo "==> Smoke Tests: $ENVIRONMENT / $FUNCTION_APP_NAME"
echo ""

# ── 1. Function App health endpoint (anonymous GET /api/health -> 200 {"status":"ok"}) ──
echo "Check 1 - Function App health endpoint"
HOST=$(az functionapp show --name "$FUNCTION_APP_NAME" --resource-group "$RESOURCE_GROUP" \
    "${SUB_ARGS[@]}" --query defaultHostName -o tsv 2>/dev/null || true)
if [[ -n "$HOST" ]]; then
  RESP=$(http_request GET "https://$HOST/api/health")
  CODE=$(status_of "$RESP")
  HEALTH=$(body_of "$RESP" | jq -r '.status // empty' 2>/dev/null || true)
  if [[ "$CODE" == "200" && "$HEALTH" == "ok" ]]; then
    add_row "Function health /api/health" "PASS" "HTTP 200 {\"status\":\"ok\"}"
  elif [[ "$CODE" == "200" ]]; then
    add_row "Function health /api/health" "FAIL" "HTTP 200 but body is not {\"status\":\"ok\"}"
  else
    add_row "Function health /api/health" "FAIL" "HTTP $CODE (expected 200 from the anonymous health route)"
  fi
else
  add_row "Function health /api/health" "FAIL" "Could not resolve Function App hostname"
fi

# ── 1b. API Management gateway (AWS API Gateway target) ───────────────────────
if [[ -n "$APIM_GATEWAY_URL" ]]; then
  echo "Check 1b - API Management gateway"
  APIM_URL="${APIM_GATEWAY_URL%/}/${APIM_HEALTH_PATH#/}"
  APIM_HEADERS=()
  [[ -n "${APIM_SUBSCRIPTION_KEY:-}" ]] && APIM_HEADERS=(-H "Ocp-Apim-Subscription-Key: $APIM_SUBSCRIPTION_KEY")
  RESP=$(http_request GET "$APIM_URL" "" ${APIM_HEADERS[@]+"${APIM_HEADERS[@]}"})
  CODE=$(status_of "$RESP")
  if [[ "$CODE" == "200" ]]; then
    add_row "APIM gateway health" "PASS" "HTTP 200 from $APIM_URL"
  elif [[ "$CODE" == "401" && -z "${APIM_SUBSCRIPTION_KEY:-}" ]]; then
    add_row "APIM gateway health" "FAIL" "HTTP 401 from $APIM_URL; set APIM_SUBSCRIPTION_KEY"
  else
    add_row "APIM gateway health" "FAIL" "HTTP $CODE from $APIM_URL"
  fi
fi

# ── 2. Managed identity ───────────────────────────────────────────────────────
echo "Check 2 — Managed identity"
PRINCIPAL_ID=$(az functionapp identity show --name "$FUNCTION_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" "${SUB_ARGS[@]}" --query principalId -o tsv 2>/dev/null || true)
if [[ -n "$PRINCIPAL_ID" && "$PRINCIPAL_ID" != "null" ]]; then
  add_row "Managed identity" "PASS" "principalId: $PRINCIPAL_ID"
else
  add_row "Managed identity" "FAIL" "No system-assigned managed identity found"
fi

# ── 3. Key Vault secret read ──────────────────────────────────────────────────
echo "Check 3 — Key Vault secret resolution"
SECRET_VAL=$(az keyvault secret show --vault-name "$KEY_VAULT_NAME" --name "TestSecret" \
    "${SUB_ARGS[@]}" --query value -o tsv 2>/dev/null || true)
if [[ -n "$SECRET_VAL" ]]; then
  add_row "Key Vault secret read" "PASS" "TestSecret resolved"
else
  add_row "Key Vault secret read" "FAIL" "Could not read TestSecret from $KEY_VAULT_NAME"
fi

# ── 4a. Blob Storage smoke test ───────────────────────────────────────────────
if [[ -n "$STORAGE_ACCOUNT_NAME" ]]; then
  echo "Check 4 — Blob Storage write/read/delete"
  TEST_BLOB="smoke-test-$(date +%Y%m%d%H%M%S).txt"
  if az storage blob upload \
      --account-name "$STORAGE_ACCOUNT_NAME" \
      --container-name "$STORAGE_CONTAINER_NAME" \
      --name "$TEST_BLOB" \
      --data "smoke-test $(date -u +%FT%TZ)" \
      --auth-mode login "${SUB_ARGS[@]}" &>/dev/null; then
    EXISTS=$(az storage blob show --account-name "$STORAGE_ACCOUNT_NAME" \
        --container-name "$STORAGE_CONTAINER_NAME" --name "$TEST_BLOB" \
        --auth-mode login "${SUB_ARGS[@]}" --query name -o tsv 2>/dev/null || true)
    if [[ "$EXISTS" == "$TEST_BLOB" ]]; then
      az storage blob delete --account-name "$STORAGE_ACCOUNT_NAME" \
          --container-name "$STORAGE_CONTAINER_NAME" --name "$TEST_BLOB" \
          --auth-mode login "${SUB_ARGS[@]}" &>/dev/null || true
      add_row "Blob Storage write/read/delete" "PASS" "Test blob created, verified, deleted"
    else
      add_row "Blob Storage write/read/delete" "FAIL" "Blob not found after upload"
    fi
  else
    add_row "Blob Storage write/read/delete" "FAIL" "Upload failed"
  fi
fi

# ── 4b. Cosmos DB (NoSQL) data-plane write/read/delete ───────────────────────
# Uses the data-plane REST API with a Microsoft Entra token. The caller needs a Cosmos DB
# data-plane role (for example Cosmos DB Built-in Data Contributor) on the account.
if [[ -n "$COSMOS_ACCOUNT_NAME" || -n "$COSMOS_DATABASE" || -n "$COSMOS_CONTAINER" ]]; then
  echo "Check 4b - Cosmos DB write/read/delete"
  if [[ -z "$COSMOS_ACCOUNT_NAME" || -z "$COSMOS_DATABASE" || -z "$COSMOS_CONTAINER" ]]; then
    add_row "Cosmos DB write/read/delete" "FAIL" "--cosmos-account-name, --cosmos-database and --cosmos-container are all required"
  else
    COSMOS_TOKEN=$(az account get-access-token --resource "https://cosmos.azure.com" \
        "${SUB_ARGS[@]}" --query accessToken -o tsv 2>/dev/null || true)
    if [[ -z "$COSMOS_TOKEN" ]]; then
      add_row "Cosmos DB write/read/delete" "FAIL" "Could not get an Entra token for https://cosmos.azure.com"
    else
      COSMOS_BASE="https://${COSMOS_ACCOUNT_NAME}.documents.azure.com/dbs/${COSMOS_DATABASE}/colls/${COSMOS_CONTAINER}"
      COSMOS_HEADERS=(
        -H "Authorization: type%3Daad%26ver%3D1.0%26sig%3D${COSMOS_TOKEN}"
        -H "x-ms-version: 2018-12-31"
        -H "x-ms-date: $(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S GMT')"
      )
      RESP=$(http_request GET "$COSMOS_BASE" "" "${COSMOS_HEADERS[@]}")
      CODE=$(status_of "$RESP")
      PK_PATHS=$(body_of "$RESP" | jq -c '.partitionKey.paths // empty' 2>/dev/null || true)
      if [[ "$CODE" != "200" || -z "$PK_PATHS" ]]; then
        add_row "Cosmos DB write/read/delete" "FAIL" "Container metadata read returned HTTP $CODE"
      else
        TEST_ID="smoke-test-$(date +%Y%m%d%H%M%S)"
        DOC=$(jq -cn --arg id "$TEST_ID" --argjson paths "$PK_PATHS" \
          'reduce $paths[] as $p ({id: $id, smokeTest: true, ttl: 60};
             setpath($p | ltrimstr("/") | split("/"); $id))')
        PK_HEADER=$(jq -cn --arg id "$TEST_ID" --argjson paths "$PK_PATHS" '[$paths[] | $id]')
        DOC_HEADERS=("${COSMOS_HEADERS[@]}" -H "x-ms-documentdb-partitionkey: $PK_HEADER")
        CREATE=$(status_of "$(http_request POST "$COSMOS_BASE/docs" "$DOC" \
            "${DOC_HEADERS[@]}" -H "Content-Type: application/json")")
        if [[ "$CREATE" != "201" ]]; then
          add_row "Cosmos DB write/read/delete" "FAIL" "Create document returned HTTP $CREATE (expected 201)"
        else
          READ=$(status_of "$(http_request GET "$COSMOS_BASE/docs/$TEST_ID" "" "${DOC_HEADERS[@]}")")
          DELETE=$(status_of "$(http_request DELETE "$COSMOS_BASE/docs/$TEST_ID" "" "${DOC_HEADERS[@]}")")
          if [[ "$READ" == "200" && "$DELETE" == "204" ]]; then
            add_row "Cosmos DB write/read/delete" "PASS" "Document $TEST_ID created (201), read (200), deleted (204)"
          else
            add_row "Cosmos DB write/read/delete" "FAIL" "Read HTTP $READ (expected 200), delete HTTP $DELETE (expected 204)"
          fi
        fi
      fi
    fi
  fi
fi

# ── 4c. Service Bus queue send ────────────────────────────────────────────────
# Sends one message with a 60 s time-to-live and Label "smoke-test". The caller needs
# Azure Service Bus Data Sender on the queue. Consumers should ignore Label "smoke-test".
if [[ -n "$SERVICE_BUS_NAMESPACE" || -n "$SERVICE_BUS_QUEUE_NAME" ]]; then
  echo "Check 4c - Service Bus send"
  if [[ -z "$SERVICE_BUS_NAMESPACE" || -z "$SERVICE_BUS_QUEUE_NAME" ]]; then
    add_row "Service Bus message send" "FAIL" "--service-bus-namespace and --service-bus-queue-name are both required"
  else
    SB_TOKEN=$(az account get-access-token --resource "https://servicebus.azure.net" \
        "${SUB_ARGS[@]}" --query accessToken -o tsv 2>/dev/null || true)
    if [[ -z "$SB_TOKEN" ]]; then
      add_row "Service Bus message send" "FAIL" "Could not get an Entra token for https://servicebus.azure.net"
    else
      SB_URL="https://${SERVICE_BUS_NAMESPACE}.servicebus.windows.net/${SERVICE_BUS_QUEUE_NAME}/messages"
      CODE=$(status_of "$(http_request POST "$SB_URL" '{"smokeTest":true}' \
          -H "Authorization: Bearer $SB_TOKEN" \
          -H "Content-Type: application/json" \
          -H 'BrokerProperties: {"TimeToLive":60,"Label":"smoke-test"}')")
      if [[ "$CODE" == "201" ]]; then
        add_row "Service Bus message send" "PASS" "HTTP 201, message sent to $SERVICE_BUS_QUEUE_NAME"
      else
        add_row "Service Bus message send" "FAIL" "HTTP $CODE from $SB_URL (expected 201)"
      fi
    fi
  fi
fi

# ── 5. Log Analytics ingestion ────────────────────────────────────────────────
if [[ -n "$LOG_ANALYTICS_WORKSPACE_ID" ]]; then
  echo "Check 5 — Log Analytics ingestion"
  ROW_COUNT=$(az monitor log-analytics query \
      --workspace "$LOG_ANALYTICS_WORKSPACE_ID" \
      --analytics-query "AzureActivity | take 5" \
      --output json 2>/dev/null | jq 'length' 2>/dev/null || echo 0)
  if [[ "$ROW_COUNT" -gt 0 ]]; then
    add_row "Log Analytics ingestion" "PASS" "$ROW_COUNT AzureActivity row(s) returned"
  else
    add_row "Log Analytics ingestion" "FAIL" "No rows — ingestion may not have started (wait 5-10 min)"
  fi
fi

# ── Write report ──────────────────────────────────────────────────────────────
STATUS="PASSED"
[[ "$FAILED" -gt 0 ]] && STATUS="FAILED"

{
  echo "# Smoke Test Report — $ENVIRONMENT"
  echo "## Status: $STATUS"
  echo ""
  echo "**Date:** $(date -u '+%Y-%m-%d %H:%M:%S') UTC"
  echo "**Function App:** $FUNCTION_APP_NAME"
  echo "**Resource Group:** $RESOURCE_GROUP"
  echo ""
  echo "| Check | Result | Details |"
  echo "|---|---|---|"
  for row in "${ROWS[@]}"; do echo "$row"; done
  echo ""
  echo "## Summary"
  echo "- Passed: $PASSED"
  echo "- Failed: $FAILED"
} > "$REPORT_FILE"

echo ""
echo "Report written to $REPORT_FILE"

if [[ "$FAILED" -gt 0 ]]; then
  echo "RESULT: FAILED ($FAILED check(s) failed)"
  exit 1
fi
echo "RESULT: PASSED ($PASSED check(s))"
