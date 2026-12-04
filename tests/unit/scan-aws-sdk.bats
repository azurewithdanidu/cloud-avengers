#!/usr/bin/env bats
# Unit tests for scan-aws-sdk.sh (offline fixtures only)

SCRIPT="$BATS_TEST_DIRNAME/../../skills/sdk-migration/scripts/scan-aws-sdk.sh"

setup() {
  CLEAN="$BATS_TEST_TMPDIR/clean"
  DIRTY="$BATS_TEST_TMPDIR/dirty"
  mkdir -p "$CLEAN" "$DIRTY"
  cat > "$CLEAN/function_app.py" <<'PY'
import azure.functions as func
from azure.identity import DefaultAzureCredential
PY
  printf 'boto3 is mentioned only in docs\n' > "$CLEAN/README.md"
  printf 'import boto3\ns3 = boto3.client("s3")\n' > "$DIRTY/handler.py"
  printf "const { S3Client } = require('@aws-sdk/client-s3');\n" > "$DIRTY/index.js"
}

@test "scan-aws-sdk.sh exists and is executable" {
  [ -f "$SCRIPT" ]
  [ -x "$SCRIPT" ]
}

@test "exits 0 when no AWS SDK residue is present" {
  run bash "$SCRIPT" "$CLEAN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"No AWS SDK residue found"* ]]
}

@test "exits 1 and lists Python and JavaScript residue" {
  run bash "$SCRIPT" "$DIRTY"
  [ "$status" -eq 1 ]
  [[ "$output" == *"handler.py"* ]]
  [[ "$output" == *"index.js"* ]]
  [[ "$output" == *"Total occurrences: 3"* ]]
}

@test "detects Java SDK v2 imports" {
  printf 'import software.amazon.awssdk.services.s3.S3Client;\n' > "$CLEAN/App.java"
  run bash "$SCRIPT" "$CLEAN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"App.java"* ]]
}

@test "exits 2 when the path does not exist" {
  run bash "$SCRIPT" "$BATS_TEST_TMPDIR/missing"
  [ "$status" -eq 2 ]
  [[ "$output" == *"path not found"* ]]
}

@test "exits 2 on an unknown option" {
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown option"* ]]
}

@test "exits 2 on more than one path argument" {
  run bash "$SCRIPT" "$CLEAN" "$DIRTY"
  [ "$status" -eq 2 ]
}

@test "defaults to outputs/azure-functions relative to the working directory" {
  mkdir -p "$BATS_TEST_TMPDIR/repo/outputs/azure-functions"
  cp "$CLEAN/function_app.py" "$BATS_TEST_TMPDIR/repo/outputs/azure-functions/"
  cd "$BATS_TEST_TMPDIR/repo"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}
