#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../../skills/aws-to-azure-mapping/scripts/lookup-service.sh"

setup() {
  CATALOGUE="$BATS_TEST_TMPDIR/catalogue.json"
  cat > "$CATALOGUE" <<'JSON'
{"schema_version":1,"services":{
  "AWS::SQS":{"name":"Amazon SQS","tier":"partial","azure_target":"Azure Service Bus queues","discovery":"cloudcontrol","owner_skill":"eventing-and-messaging","avm_modules":["avm/res/service-bus/namespace"],
    "resource_types":{
      "AWS::SQS::Queue":{"cloudcontrol_list":true,"discovery":"cloudcontrol","azure_target":"Service Bus queue"},
      "AWS::SQS::QueuePolicy":{"cloudcontrol_list":false,"discovery":"aws-api","discovery_api":"aws sqs get-queue-attributes","tier":"manual"}}}}}
JSON
}

@test "lookup merges service defaults with type overrides" {
  run bash "$SCRIPT" --catalogue "$CATALOGUE" AWS::SQS::Queue
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '
    .azure_target == "Service Bus queue" and .tier == "partial" and .owner_skill == "eventing-and-messaging"
    and .resource_type == "AWS::SQS::Queue" and .service_prefix == "AWS::SQS"
    and .type_in_catalogue == true and .cloudcontrol_list == true and (has("resource_types") | not)'
}

@test "lookup applies per-type discovery and tier overrides" {
  run bash "$SCRIPT" --catalogue "$CATALOGUE" AWS::SQS::QueuePolicy
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.discovery == "aws-api" and .discovery_api == "aws sqs get-queue-attributes" and .tier == "manual" and .azure_target == "Azure Service Bus queues"'
}

@test "lookup treats an unlisted type of a known service as manual" {
  run bash "$SCRIPT" --catalogue "$CATALOGUE" AWS::SQS::NewThing
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.type_in_catalogue == false and .tier == "manual" and .service_prefix == "AWS::SQS"'
}

@test "lookup exits 3 for an unknown service prefix" {
  run bash "$SCRIPT" --catalogue "$CATALOGUE" AWS::NotAService::Thing
  [ "$status" -eq 3 ]
  [[ "$output" == *"AWS::NotAService"* ]]
}

@test "lookup exits 2 on usage errors" {
  for args in "" "Lambda" "AWS::Lambda" "AWS::Lambda::Function extra" "--bogus AWS::SQS::Queue" "--catalogue"; do
    # shellcheck disable=SC2086
    run bash "$SCRIPT" $args
    [ "$status" -eq 2 ] || { echo "args '$args' gave $status"; return 1; }
  done
}

@test "lookup resolves real catalogue entries" {
  run bash "$SCRIPT" AWS::ElastiCache::ReplicationGroup
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.azure_target == "Azure Managed Redis instance" and .cloudcontrol_list == false and .discovery == "aws-api"'
}
