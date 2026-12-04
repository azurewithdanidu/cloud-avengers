#!/usr/bin/env bash
# Regenerate the dated snapshot of public AWS CloudFormation resource types.
#
# Usage: refresh-cfn-snapshot.sh [--output <path>] [--spec-file <json|json.gz>] [--cc-file <html>]
#
# Sources:
#   1. CloudFormation resource specification (gzip JSON), all AWS:: types except AWS::Serverless::
#   2. Cloud Control API supported-resources page, for types that appear only there
#
# The script only writes the snapshot. It never edits
# skills/aws-to-azure-mapping/references/service-catalogue.json; add catalogue entries for
# new service prefixes by hand (tests/unit/service-catalogue.bats names the missing ones).
#
# Requires: curl, jq, gzip, grep, sed, sort.

set -euo pipefail

SPEC_URL="https://d1uauaxba7bl26.cloudfront.net/latest/gzip/CloudFormationResourceSpecification.json"
CC_URL="https://docs.aws.amazon.com/cloudcontrolapi/latest/userguide/supported-resources.html"
OUTPUT="tests/fixtures/cfn-resource-types.txt"
SPEC_FILE=""
CC_FILE=""

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)    OUTPUT="${2:?--output needs a value}"; shift 2 ;;
    --spec-file) SPEC_FILE="${2:?--spec-file needs a value}"; shift 2 ;;
    --cc-file)   CC_FILE="${2:?--cc-file needs a value}"; shift 2 ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

for tool in jq gzip; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool is required" >&2; exit 1; }
done

mkdir -p "$(dirname "$OUTPUT")"
WORK_DIR="$(dirname "$OUTPUT")/.refresh-cfn-snapshot.$$"
mkdir -p "$WORK_DIR"
trap 'rm -rf "$WORK_DIR"' EXIT

spec_raw="$WORK_DIR/spec.raw"
spec_json="$WORK_DIR/spec.json"
cc_html="$WORK_DIR/cc.html"

if [[ -n "$SPEC_FILE" ]]; then
  cp "$SPEC_FILE" "$spec_raw"
else
  command -v curl >/dev/null 2>&1 || { echo "ERROR: curl is required" >&2; exit 1; }
  curl -sSfL "$SPEC_URL" -o "$spec_raw"
fi

# The CDN serves gzip bytes; local copies may already be decompressed.
if gzip -t "$spec_raw" >/dev/null 2>&1; then
  gzip -dc "$spec_raw" > "$spec_json"
else
  cp "$spec_raw" "$spec_json"
fi

spec_version=$(jq -er '.ResourceSpecificationVersion' "$spec_json")

if [[ -n "$CC_FILE" ]]; then
  cp "$CC_FILE" "$cc_html"
else
  curl -sSfL "$CC_URL" -o "$cc_html"
fi

cc_updated=$(grep -o 'Table last updated: [^<]*' "$cc_html" | head -n1 | sed 's/Table last updated: //' || true)
[[ -n "$cc_updated" ]] || cc_updated="unknown"

types_file="$WORK_DIR/types.txt"
{
  jq -r '.ResourceTypes | keys[]' "$spec_json"
  grep -o '<code class="code">AWS::[A-Za-z0-9]*::[A-Za-z0-9]*</code>' "$cc_html" \
    | sed -e 's/<code class="code">//' -e 's/<\/code>//' || true
} | grep -E '^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$' \
  | grep -v '^AWS::Serverless::' \
  | LC_ALL=C sort -u > "$types_file"

type_count=$(wc -l < "$types_file" | tr -d ' ')
prefix_count=$(cut -d: -f3 "$types_file" | LC_ALL=C sort -u | wc -l | tr -d ' ')

if [[ "$type_count" -lt 1000 ]]; then
  echo "ERROR: only $type_count resource types parsed; refusing to overwrite $OUTPUT" >&2
  exit 1
fi

{
  echo "# AWS CloudFormation resource types snapshot (one AWS::Service::Type per line, sorted)"
  echo "# Source: $SPEC_URL"
  echo "# ResourceSpecificationVersion: $spec_version"
  echo "# Also includes types listed only on: $CC_URL (Table last updated: $cc_updated)"
  echo "# Excludes: non-AWS namespaces (for example Alexa::) and the AWS::Serverless transform"
  echo "# Generated: $(date -u +%Y-%m-%d)"
  echo "# Resource types: $type_count; service prefixes: $prefix_count"
  echo "# Regenerate: .github/scripts/catalogue/refresh-cfn-snapshot.sh (or .ps1)"
  cat "$types_file"
} > "$OUTPUT"

echo "Wrote $OUTPUT: $type_count resource types across $prefix_count service prefixes (spec $spec_version, Cloud Control table $cc_updated)"
