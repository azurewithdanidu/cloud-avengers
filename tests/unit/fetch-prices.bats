#!/usr/bin/env bats
# Unit tests for fetch-prices.sh. The network is never called: a stub `curl`
# on PATH returns canned Azure Retail Prices API pages.

SCRIPT="$BATS_TEST_DIRNAME/../../skills/cost-estimator/scripts/fetch-prices.sh"

setup() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  export CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  : > "$CURL_LOG"
  cat > "$BATS_TEST_TMPDIR/bin/curl" <<'STUB'
#!/usr/bin/env bash
url="${*: -1}"
printf '%s\n' "$url" >> "$CURL_LOG"
case "${CURL_MODE:-ok}" in
  fail)
    echo "curl: (22) The requested URL returned error: 500" >&2
    exit 22
    ;;
  empty)
    echo '{"Items":[],"NextPageLink":null,"Count":0}'
    ;;
  fallback)
    if [[ "$url" == *"Azure%20Functions"* ]]; then
      echo '{"Items":[],"NextPageLink":null,"Count":0}'
    else
      echo '{"Items":[{"skuName":"Standard","meterName":"Execution Time","retailPrice":0.000016,"unitOfMeasure":"1 GB Second"}],"NextPageLink":null,"Count":1}'
    fi
    ;;
  ok)
    if [[ "$url" == *"page=2"* ]]; then
      echo '{"Items":[{"skuName":"EP1","meterName":"Premium vCPU Duration","retailPrice":0.173,"unitOfMeasure":"1 Hour"}],"NextPageLink":null,"Count":1}'
    else
      echo '{"Items":[{"skuName":"EP2","meterName":"Premium Memory Duration","retailPrice":0.5,"unitOfMeasure":"1 Hour"},{"skuName":"Standard","meterName":"Total Executions","retailPrice":0.2,"unitOfMeasure":"10M"}],"NextPageLink":"https://prices.azure.com/api/retail/prices?page=2","Count":2}'
    fi
    ;;
esac
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "fetch-prices.sh exists" {
  [ -f "$SCRIPT" ]
}

@test "fetch-prices.sh is executable" {
  [ -x "$SCRIPT" ]
}

@test "fetch-prices.sh --help exits 0 and shows usage" {
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "fetch-prices.sh fails without SERVICE_NAME" {
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"SERVICE_NAME is required"* ]]
  [ ! -s "$CURL_LOG" ]
}

@test "fetch-prices.sh requires ARM_REGION and has no default region" {
  run bash "$SCRIPT" "Functions"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ARM_REGION is required"* ]]
  [ ! -s "$CURL_LOG" ]
}

@test "fetch-prices.sh follows NextPageLink and prints rows sorted by price" {
  run bash "$SCRIPT" "Functions" eastus
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$CURL_LOG")" -eq 2 ]
  [[ "$output" == *"Retrieved 3 price meter(s)"* ]]
  first_row=$(printf '%s\n' "$output" | grep -m1 '^| EP\|^| Standard')
  [[ "$first_row" == *"EP1"* ]]
}

@test "fetch-prices.sh builds an encoded OData filter with region and SKU" {
  run bash "$SCRIPT" "Functions" eastus "EP1"
  [ "$status" -eq 0 ]
  first_url=$(head -n1 "$CURL_LOG")
  [[ "$first_url" == "https://prices.azure.com/api/retail/prices?api-version="* ]]
  [[ "$first_url" == *"serviceName%20eq%20%27Functions%27"* ]]
  [[ "$first_url" == *"armRegionName%20eq%20%27eastus%27"* ]]
  [[ "$first_url" == *"contains%28skuName%2C%27EP1%27%29"* ]]
}

@test "fetch-prices.sh escapes single quotes in OData literals" {
  run bash "$SCRIPT" "O'Brien" eastus
  [ "$status" -eq 0 ]
  [[ "$(head -n1 "$CURL_LOG")" == *"O%27%27Brien"* ]]
}

@test "fetch-prices.sh retries without the Azure prefix when no rows match" {
  CURL_MODE=fallback run bash "$SCRIPT" "Azure Functions" eastus
  [ "$status" -eq 0 ]
  [[ "$output" == *"Retrying with 'Functions'"* ]]
  [[ "$output" == *"Retrieved 1 price meter(s)"* ]]
}

@test "fetch-prices.sh exits 1 when no pricing rows are returned" {
  CURL_MODE=empty run bash "$SCRIPT" "Functions" eastus
  [ "$status" -eq 1 ]
  [[ "$output" == *"No pricing results"* ]]
}

@test "fetch-prices.sh exits 1 when the API request fails" {
  CURL_MODE=fail run bash "$SCRIPT" "Functions" eastus
  [ "$status" -eq 1 ]
  [[ "$output" == *"request failed"* ]]
}
