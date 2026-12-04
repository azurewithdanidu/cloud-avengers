#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

SCRIPT="$BATS_TEST_DIRNAME/../../skills/migration-assessment/scripts/score-complexity.sh"

setup() {
  WORK="$BATS_TEST_TMPDIR/artifacts"
  mkdir -p "$WORK"
  INVENTORY="$WORK/aws-inventory.json"
  cat > "$INVENTORY" <<'JSON'
{"services":{
  "lambda":{"service_type":"AWS::Lambda::Function","count":2,"resources":[{"name":"a","arn":"arn:a"},{"name":"b","arn":"arn:b"}]},
  "AWS::EKS::Cluster":{"service_type":"AWS::EKS::Cluster","count":1,"resources":[{"name":"eks","arn":"arn:eks"}]},
  "msk":{"service_type":"AWS::MSK::Cluster","count":1,"resources":[{"name":"kafka","arn":"arn:kafka"}]},
  "s3":{"service_type":"AWS::S3::Bucket","count":1,"resources":[{"name":"bucket","arn":"arn:bucket"}]}
},"unmapped_resources":[]}
JSON
}

row() {
  printf '%s\n' "$output" | grep -E "^\| $1 \|"
}

@test "script exists and is executable" {
  [ -f "$SCRIPT" ]
  [ -x "$SCRIPT" ]
}

@test "Lambda defaults to Medium, never Low" {
  run bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  [[ "$(row Lambda)" == *"| Medium |"* ]]
}

@test "CloudFormation-typed service keys normalise to the service segment" {
  run bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  [[ "$(row AWS::EKS::Cluster)" == *"| High |"* ]]
  [[ "$output" != *"UNMAPPED: AWS::EKS::Cluster"* ]]
}

@test "unknown services score High and print UNMAPPED to stderr" {
  run --separate-stderr bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  [[ "$(row AWS::MSK::Cluster)" == *"| High |"* ]]
  [[ "$stderr" == *"UNMAPPED: msk (AWS::MSK::Cluster)"* ]]
  [[ "$stderr" != *"UNMAPPED: lambda"* ]]
}

@test "services with resources in unmapped_resources score High" {
  jq '.unmapped_resources = [{"resource_type":"AWS::S3::Bucket","arn":"arn:bucket","region":"us-east-1","reason":"no-azure-equivalent","manual_checklist":"x"}]' \
    "$INVENTORY" > "$WORK/tmp.json" && mv "$WORK/tmp.json" "$INVENTORY"
  run --separate-stderr bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  [[ "$(row S3)" == *"| High |"* ]]
  [[ "$stderr" == *"UNMAPPED: s3"* ]]
}

@test "Service Complexity Matrix in assessment-report.md takes precedence" {
  cat > "$WORK/assessment-report.md" <<'MD'
## Service Complexity Matrix

| Service | Logical ID | Count | Complexity | Effort (Days) | Risk Flags | Azure Equivalent | Notes |
|---|---|---|---|---|---|---|---|
| Lambda | Fn | 2 | High | 3–5 | Layers | Azure Functions | Rewrite |

## Risk Register
MD
  run bash "$SCRIPT" "$INVENTORY"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Parsing Service Complexity Matrix"* ]]
  [[ "$(row Lambda)" == *"| High | 4 |"* ]]
}

@test "missing inventory exits 1 and unknown options exit 2" {
  run bash "$SCRIPT" "$WORK/absent.json"
  [ "$status" -eq 1 ]
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
}
