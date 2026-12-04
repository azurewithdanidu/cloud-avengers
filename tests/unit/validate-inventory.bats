#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../../skills/aws-inventory-scan/scripts/validate-inventory.sh"

setup() {
  INVENTORY="$BATS_TEST_TMPDIR/inventory.json"
  CATALOGUE="$BATS_TEST_TMPDIR/catalogue.json"
  cat > "$INVENTORY" <<'JSON'
{"discovery_timestamp":"2026-11-13T00:00:00Z","aws_account_id":"123456789012","aws_region":"us-east-1","aws_regions_scanned":["us-east-1","eu-west-1"],"scope":"single-account","iac_sources":[{"type":"sam","path":"template.yaml","migration_path":"automated"}],"coverage":{"tagging_api_resource_count":1,"inventoried_count":1,"excluded":[],"enumeration_gaps":[]},"services":{"lambda":{"service_type":"AWS::Lambda::Function","count":1,"resources":[{"name":"handler","arn":"arn:aws:lambda:us-east-1:123456789012:function:handler","region":"us-east-1","discovery_source":"cloudcontrol"}]}},"unmapped_resources":[]}
JSON
  cat > "$CATALOGUE" <<'JSON'
{"schema_version":1,"services":{"AWS::Lambda":{"tier":"full","discovery":"cloudcontrol"},"AWS::S3":{"tier":"full","discovery":"cloudcontrol"},"AWS::IoT":{"tier":"manual","discovery":"cloudcontrol"}}}
JSON
}

add_resource() {
  # add_resource <service-key> <cfn-type> <arn> <region>
  jq --arg k "$1" --arg t "$2" --arg a "$3" --arg r "$4" '
    .services[$k] = {service_type: $t, count: 1, resources: [{name: $k, arn: $a, region: $r, resource_type: $t}]}
    | .coverage.tagging_api_resource_count += 1 | .coverage.inventoried_count += 1' "$INVENTORY"
}

@test "inventory validator accepts complete typed inventory" {
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$INVENTORY"
  [ "$status" -eq 0 ]
}

@test "inventory validator rejects incorrect counts and malformed resources" {
  for mutation in \
    '.services.lambda.count = 2' \
    '.services.lambda.count = 1.5' \
    '.services.lambda.count = "1"' \
    '.services.lambda.resources = [42]' \
    '.services.lambda.resources[0].name = false' \
    '.services.lambda.resources[0].region = " "' \
    '.services.lambda.resources[0].discovery_source = "cli"' \
    '.aws_account_id = 123456789012' \
    '.services = []'; do
    jq "$mutation" "$INVENTORY" > "$BATS_TEST_TMPDIR/invalid.json"
    run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/invalid.json"
    [ "$status" -eq 1 ] || { echo "accepted: $mutation"; return 1; }
  done
}

@test "inventory validator enforces multi-region, scope, IaC source, and coverage fields" {
  for mutation in \
    'del(.aws_regions_scanned)' \
    '.aws_regions_scanned = []' \
    '.aws_regions_scanned = ["eu-west-1"]' \
    '.services.lambda.resources[0].region = "ap-south-1"' \
    '.scope = "org"' \
    '.scope = "organization"' \
    'del(.iac_sources)' \
    '.iac_sources = [{"type":"terraform","path":"main.tf","migration_path":"automated"}]' \
    '.iac_sources = [{"type":"pulumi","migration_path":"manual"}]' \
    'del(.coverage)' \
    '.coverage.enumeration_gaps = ["elasticache eu-west-1 throttled"]' \
    '.coverage.tagging_api_resource_count = 5'; do
    jq "$mutation" "$INVENTORY" > "$BATS_TEST_TMPDIR/invalid.json"
    run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/invalid.json"
    [ "$status" -eq 1 ] || { echo "accepted: $mutation"; return 1; }
  done
}

@test "inventory validator accepts global resources, organization scope, and excluded tagging ARNs" {
  jq '.scope = "organization" | .organization_id = "o-abc123"
      | .iac_sources += [{"type":"console","path":"","migration_path":"manual"}]
      | .services.lambda.resources[0].region = "global"
      | .coverage.tagging_api_resource_count = 2
      | .coverage.excluded = [{"arn":"arn:aws:cloudformation:us-east-1:123456789012:stack/CDKToolkit/x","reason":"CDK bootstrap stack"}]' \
    "$INVENTORY" > "$BATS_TEST_TMPDIR/valid.json"
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/valid.json"
  [ "$status" -eq 0 ]
}

@test "unknown and manual-tier types are accepted only when listed in unmapped_resources" {
  add_resource msk AWS::MSK::Cluster arn:aws:kafka:us-east-1:123456789012:cluster/c1 us-east-1 > "$BATS_TEST_TMPDIR/msk.json"
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/msk.json"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not-in-catalogue"* ]]

  jq '.unmapped_resources = [{"resource_type":"AWS::MSK::Cluster","arn":"arn:aws:kafka:us-east-1:123456789012:cluster/c1","region":"us-east-1","reason":"not-in-catalogue","manual_checklist":"skills/migration-assessment/references/manual-migration-checklist.md"}]' \
    "$BATS_TEST_TMPDIR/msk.json" > "$BATS_TEST_TMPDIR/msk-listed.json"
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/msk-listed.json"
  [ "$status" -eq 0 ]

  INVENTORY="$BATS_TEST_TMPDIR/msk-listed.json" add_resource iot AWS::IoT::Thing arn:aws:iot:eu-west-1:123456789012:thing/t1 eu-west-1 > "$BATS_TEST_TMPDIR/iot.json"
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/iot.json"
  [ "$status" -eq 1 ]
  [[ "$output" == *"tier-manual"* ]]
}

@test "unmapped entries must be complete and present in services" {
  for entry in \
    '{"resource_type":"AWS::MSK::Cluster","arn":"arn:aws:kafka:us-east-1:1:cluster/missing","region":"us-east-1","reason":"not-in-catalogue","manual_checklist":"x"}' \
    '{"resource_type":"AWS::Lambda::Function","arn":"arn:aws:lambda:us-east-1:123456789012:function:handler","region":"us-east-1","reason":"other","manual_checklist":"x"}' \
    '{"resource_type":"AWS::Lambda::Function","arn":"arn:aws:lambda:us-east-1:123456789012:function:handler","region":"us-east-1","reason":"no-azure-equivalent"}'; do
    jq --argjson e "$entry" '.unmapped_resources = [$e]' "$INVENTORY" > "$BATS_TEST_TMPDIR/invalid.json"
    run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/invalid.json"
    [ "$status" -eq 1 ] || { echo "accepted: $entry"; return 1; }
  done
  jq 'del(.unmapped_resources)' "$INVENTORY" > "$BATS_TEST_TMPDIR/invalid.json"
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$BATS_TEST_TMPDIR/invalid.json"
  [ "$status" -eq 1 ]
}

@test "missing catalogue skips the routing check with a warning" {
  add_resource msk AWS::MSK::Cluster arn:aws:kafka:us-east-1:123456789012:cluster/c1 us-east-1 > "$BATS_TEST_TMPDIR/msk.json"
  run bash "$SCRIPT" --catalogue "$BATS_TEST_TMPDIR/absent.json" "$BATS_TEST_TMPDIR/msk.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"skipping catalogue routing check"* ]]
}

@test "inventory validator rejects unknown options with exit code 2" {
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" --catalogue
  [ "$status" -eq 2 ]
}

@test "documented inventory example passes the executable contract" {
  awk '/^```json$/ {capture=1; next} capture && /^```$/ {exit} capture {print}' \
    "$BATS_TEST_DIRNAME/../../skills/aws-inventory-scan/references/output-schemas.md" > "$INVENTORY"
  run bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --catalogue "$CATALOGUE" "$INVENTORY"
  [ "$status" -eq 0 ]
}
