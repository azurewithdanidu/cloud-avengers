#!/usr/bin/env bats
# Completeness and schema checks for the AWS-to-Azure service catalogue.

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
CATALOGUE="$REPO_ROOT/skills/aws-to-azure-mapping/references/service-catalogue.json"
SNAPSHOT="$REPO_ROOT/tests/fixtures/cfn-resource-types.txt"

# New skills from the Wave 2 implementation brief; they may not exist on disk yet.
NEW_SKILLS="iac-transformation data-migration containers-to-aca-aks rds-to-azure-databases networking-migration step-functions-to-durable-functions eventing-and-messaging"

snapshot_types() {
  grep -v '^#' "$SNAPSHOT" | grep -v '^[[:space:]]*$'
}

# Prints "<missing prefix> (<first type>)" for every snapshot service prefix without a catalogue entry.
missing_prefixes() {
  local catalogue="$1"
  local types_json
  types_json=$(snapshot_types | jq -R . | jq -s .)
  jq -r --argjson types "$types_json" '
    (.services | keys) as $known
    | [$types[] | {prefix: (split("::")[0:2] | join("::")), type: .}]
    | group_by(.prefix)[]
    | select(.[0].prefix as $p | $known | index($p) | not)
    | "\(.[0].prefix) (\(.[0].type))"
  ' "$catalogue"
}

@test "snapshot is sorted, unique, well-formed and dated" {
  [ -f "$SNAPSHOT" ]
  grep -q '^# Source: https://' "$SNAPSHOT"
  grep -q '^# ResourceSpecificationVersion: ' "$SNAPSHOT"
  grep -Eq '^# Generated: [0-9]{4}-[0-9]{2}-[0-9]{2}$' "$SNAPSHOT"
  run bash -c "grep -v '^#' '$SNAPSHOT' | grep -Ev '^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$'"
  [ -z "$output" ] || { echo "malformed lines: $output"; return 1; }
  snapshot_types | LC_ALL=C sort -c -u
}

@test "catalogue is valid JSON pointing at the snapshot" {
  run jq -e '.schema_version == 1 and .snapshot == "tests/fixtures/cfn-resource-types.txt" and (.services | type == "object")' "$CATALOGUE"
  [ "$status" -eq 0 ]
}

@test "every snapshot service prefix has a catalogue entry" {
  run missing_prefixes "$CATALOGUE"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "missing catalogue entries: $output"; return 1; }
}

@test "completeness check names the type when a catalogue entry is removed" {
  jq 'del(.services["AWS::Lambda"])' "$CATALOGUE" > "$BATS_TEST_TMPDIR/catalogue.json"
  run missing_prefixes "$BATS_TEST_TMPDIR/catalogue.json"
  [ "$output" = "AWS::Lambda (AWS::Lambda::Alias)" ]
}

@test "catalogue has no service prefix that is absent from the snapshot" {
  prefixes=$(snapshot_types | cut -d: -f1-3 | sed 's/:$//' | LC_ALL=C sort -u)
  run bash -c "jq -r '.services | keys[]' '$CATALOGUE' | LC_ALL=C sort -u | LC_ALL=C comm -23 - <(echo '$prefixes')"
  [ -z "$output" ] || { echo "stale entries: $output"; return 1; }
}

@test "every entry has the required fields with allowed values" {
  run jq -r '
    def str: type == "string" and (gsub("\\s"; "") | length) > 0;
    def tier_ok: . == "full" or . == "partial" or . == "manual";
    def disc_ok: . == "cloudcontrol" or . == "aws-api";
    ["iot","analytics","compute","containers","databases","developer-tools","end-user-computing",
     "identity-security","integration","ml-ai","management-governance","media","migration-transfer",
     "networking","serverless","storage","messaging"] as $categories
    | .services | to_entries[] | .key as $k | .value as $s
    | (
        (["name","azure_target","migration_pattern","data_migration","owner_skill"][]
          | select(($s[.] // null) | str | not) | "\($k): \(.) missing or empty"),
        (select(($categories | index($s.category)) == null) | "\($k): bad category \($s.category)"),
        (select(($s.tier // "") | tier_ok | not) | "\($k): bad tier \($s.tier)"),
        (select(($s.discovery // "") | disc_ok | not) | "\($k): bad discovery \($s.discovery)"),
        (select($s.discovery == "aws-api" and (($s.discovery_api // null) | str | not)) | "\($k): aws-api without discovery_api"),
        (select(($s.avm_modules | type) != "array") | "\($k): avm_modules not an array"),
        (select(($s.avm_modules | type) == "array") | $s.avm_modules[] | select(test("^avm/(res|ptn)/[a-z0-9/-]+$") | not) | "\($k): bad avm module \(.)"),
        (select(($s.resource_types | type) != "object" or ($s.resource_types | length) == 0) | "\($k): resource_types empty"),
        (select(($s.resource_types | type) == "object") | $s.resource_types | to_entries[]
          | .key as $t | .value as $r
          | (
              (select(($t | startswith($k + "::")) | not) | "\($t): listed under \($k)"),
              (select(($r.cloudcontrol_list | type) != "boolean") | "\($t): cloudcontrol_list not boolean"),
              (select(($r.discovery // "") | disc_ok | not) | "\($t): bad discovery"),
              (select($r.discovery == "aws-api" and (($r.discovery_api // null) | str | not)) | "\($t): aws-api without discovery_api"),
              (select($r.cloudcontrol_list == true and $r.discovery != "cloudcontrol") | "\($t): listable type not using cloudcontrol"),
              (select(has("tier") and ($r.tier | tier_ok | not)) | "\($t): bad tier"),
              (select(has("avm_module") and ($r.avm_module | test("^avm/(res|ptn)/[a-z0-9/-]+$") | not)) | "\($t): bad avm_module")
            ))
      )
  ' "$CATALOGUE"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "every owner_skill is an existing skill or a planned new skill" {
  skills=$(jq -r '[.services[] | .owner_skill, ((.resource_types // {})[] | .owner_skill // empty)] | unique[]' "$CATALOGUE")
  for skill in $skills; do
    [ -d "$REPO_ROOT/skills/$skill" ] && continue
    [[ " $NEW_SKILLS " == *" $skill "* ]] && continue
    echo "unknown owner_skill: $skill"
    return 1
  done
}

@test "every resource_types key exists in the snapshot" {
  types_json=$(snapshot_types | jq -R . | jq -s 'map({(.): true}) | add')
  run jq -r --argjson known "$types_json" '.services[].resource_types | keys[] | select($known[.] | not)' "$CATALOGUE"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "types not in snapshot: $output"; return 1; }
}

@test "maintainer target decisions hold" {
  run jq -e '
    (.services["AWS::ApiGateway"].azure_target | test("API Management"))
    and (.services["AWS::ApiGatewayV2"].azure_target | test("API Management"))
    and (.services["AWS::Cognito"].azure_target | test("Entra External ID"))
    and ([.services["AWS::Cognito"] | .. | strings | select(test("B2C"))] | all(test("existing")))
    and (.services["AWS::ElastiCache"].azure_target == "Azure Managed Redis")
    and (.services["AWS::SNS"].azure_target | test("^Azure Service Bus"))
    and (.services["AWS::RDS"].azure_target | test("MySQL Flexible Server") and test("PostgreSQL Flexible Server") and test("Azure SQL"))
  ' "$CATALOGUE"
  [ "$status" -eq 0 ]
}
