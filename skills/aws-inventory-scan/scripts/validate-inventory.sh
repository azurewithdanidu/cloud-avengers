#!/usr/bin/env bash
# validate-inventory.sh — Validate aws-inventory.json before downstream agents consume it.
#
# Usage:
#   ./validate-inventory.sh [--catalogue <service-catalogue.json>] [path-to-aws-inventory.json]
#
# Default paths:
#   inventory: outputs/aws-migration-artifacts/aws-inventory.json
#   catalogue: skills/aws-to-azure-mapping/references/service-catalogue.json (relative to this skill)
#
# Requirements:
#   - jq
#
# Exit codes:
#   0 = inventory valid
#   1 = validation failed
#   2 = usage error

set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ./validate-inventory.sh [--catalogue <service-catalogue.json>] [path-to-aws-inventory.json]

Validate an AWS inventory JSON file before downstream agents consume it.

Checks:
  - File exists, is non-empty, and parses as a JSON object
  - Top-level strings: discovery_timestamp, aws_account_id, aws_region
  - aws_regions_scanned: non-empty string array that contains aws_region
  - scope (optional): single-account | organization (organization needs organization_id)
  - iac_sources: non-empty array; type cloudformation|sam|cdk-synth|terraform|console|other;
    migration_path automated|manual; only cloudformation, sam, and cdk-synth may be automated
  - services: non-empty object; each service has service_type, count == resources length,
    and object resources with name (or id), arn (or equivalent), and a region in
    aws_regions_scanned (or "global"); discovery_source, when set, is cloudcontrol|aws-api|tagging-api
  - unmapped_resources: array (may be empty); every entry has resource_type, arn, region,
    reason (not-in-catalogue|tier-manual|no-azure-equivalent), manual_checklist, and matches
    a resource in services (nothing is dropped)
  - coverage: inventoried_count + excluded == tagging_api_resource_count, enumeration_gaps empty
  - When the service catalogue exists, every AWS::<Service>::<Type> resource whose service is
    absent from the catalogue or whose tier is manual is listed in unmapped_resources
    (unknown types are accepted; they only need to be listed)

Options:
  --catalogue <path>  Service catalogue JSON. Skipped with a warning when the file is absent.
  -h, --help          Show this help.
USAGE
}

fail() {
  echo "❌ $1" >&2
  exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOGUE_PATH="${SCRIPT_DIR}/../../aws-to-azure-mapping/references/service-catalogue.json"
INVENTORY_PATH=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --catalogue)
      [[ $# -ge 2 && -n "$2" ]] || { usage >&2; echo "❌ --catalogue requires a path" >&2; exit 2; }
      CATALOGUE_PATH="$2"; shift 2 ;;
    -*) usage >&2; echo "❌ Unknown option: $1" >&2; exit 2 ;;
    *)
      [[ -z "$INVENTORY_PATH" ]] || { usage >&2; echo "❌ Unexpected argument: $1" >&2; exit 2; }
      INVENTORY_PATH="$1"; shift ;;
  esac
done
INVENTORY_PATH="${INVENTORY_PATH:-outputs/aws-migration-artifacts/aws-inventory.json}"

if ! command -v jq >/dev/null 2>&1; then
  fail "jq is required but was not found on PATH."
fi

echo "==> Validating inventory file: ${INVENTORY_PATH}"

[[ -f "${INVENTORY_PATH}" ]] || fail "Inventory file not found: ${INVENTORY_PATH}"
[[ -s "${INVENTORY_PATH}" ]] || fail "Inventory file is empty: ${INVENTORY_PATH}"

echo "==> Checking JSON syntax"
if ! jq -e 'type == "object"' "${INVENTORY_PATH}" >/dev/null 2>&1; then
  fail "Inventory file is not a valid JSON object: ${INVENTORY_PATH}"
fi

# Prints the first error message produced by a jq program, or nothing.
first_error() {
  jq -r "$@" "${INVENTORY_PATH}"
}

JQ_DEFS='
  def nonblank: type == "string" and test("\\S");
  def rkey: [.arn, .resource_arn, .identifier, .resource_id, .id, .name, .url] | map(select(nonblank)) | first;
'

echo "==> Checking top-level schema"
for key in discovery_timestamp aws_account_id aws_region; do
  if ! jq -e --arg key "$key" '.[$key] | type == "string" and test("\\S")' "${INVENTORY_PATH}" >/dev/null; then
    fail "Missing required top-level key: ${key}"
  fi
done

err=$(first_error "${JQ_DEFS}"'
  if (.aws_regions_scanned | type) != "array" or (.aws_regions_scanned | length) == 0 then
    "aws_regions_scanned must be a non-empty array of region names"
  elif any(.aws_regions_scanned[]; nonblank | not) then
    "aws_regions_scanned entries must be non-blank strings"
  elif (.aws_region as $r | any(.aws_regions_scanned[]; . == $r) | not) then
    "aws_regions_scanned must include aws_region"
  else empty end')
[[ -z "$err" ]] || fail "$err"

err=$(first_error "${JQ_DEFS}"'
  if has("scope") | not then empty
  elif (.scope | IN("single-account", "organization") | not) then
    "scope must be single-account or organization"
  elif .scope == "organization" and (.organization_id | nonblank | not) then
    "scope organization requires a non-blank organization_id"
  else empty end')
[[ -z "$err" ]] || fail "$err"

echo "==> Checking IaC sources"
err=$(first_error "${JQ_DEFS}"'
  if (.iac_sources | type) != "array" or (.iac_sources | length) == 0 then
    "iac_sources must be a non-empty array (use type console when no IaC exists)"
  else
    first(.iac_sources | to_entries[]
      | .key as $i | .value as $s
      | if ($s | type) != "object" then "iac_sources[\($i)] must be an object"
        elif ($s.type | IN("cloudformation", "sam", "cdk-synth", "terraform", "console", "other") | not) then
          "iac_sources[\($i)].type must be cloudformation, sam, cdk-synth, terraform, console, or other"
        elif ($s.migration_path | IN("automated", "manual") | not) then
          "iac_sources[\($i)].migration_path must be automated or manual"
        elif ($s.migration_path == "automated" and ($s.type | IN("cloudformation", "sam", "cdk-synth") | not)) then
          "iac_sources[\($i)] type \($s.type) must use migration_path manual"
        else empty end) // empty
  end')
[[ -z "$err" ]] || fail "$err"

if ! jq -e '.services | type == "object"' "${INVENTORY_PATH}" >/dev/null; then
  fail "Top-level key 'services' must be a JSON object."
fi
if ! jq -e '.services | length > 0' "${INVENTORY_PATH}" >/dev/null; then
  fail "The services object must contain at least one service entry."
fi

echo "==> Checking service entries"
err=$(first_error "${JQ_DEFS}"'
  .aws_regions_scanned as $regions
  | first(.services | to_entries[] | .key as $svc | .value as $s
    | if ($s | type) != "object" then "Service \($svc) must be a JSON object"
      elif ($s.service_type | nonblank | not) then "Service \($svc) is missing required field: service_type"
      elif ($s.count | type == "number" and . >= 0 and . == floor) | not then "Service \($svc) is missing a valid numeric count field"
      elif ($s.resources | type) != "array" then "Service \($svc) must include a resources array"
      elif $s.count != ($s.resources | length) then "Service \($svc) count does not match resources array length"
      else
        first($s.resources | to_entries[] | .key as $i | .value as $r
          | if ($r | type) != "object" then "Service \($svc) resources must be JSON objects"
            elif ([$r.name, $r.id, $r.identifier] | any(.[]; nonblank) | not) then "Service \($svc) resource[\($i)] is missing name or id"
            elif ([$r.arn, $r.resource_arn, $r.resource_id, $r.identifier, $r.url] | any(.[]; nonblank) | not) then "Service \($svc) resource[\($i)] is missing arn or equivalent identifier"
            elif ($r.region | nonblank | not) then "Service \($svc) resource[\($i)] is missing region"
            elif ($r.region != "global" and ($r.region as $g | any($regions[]; . == $g) | not)) then "Service \($svc) resource[\($i)] region \($r.region) is not in aws_regions_scanned"
            elif ($r | has("discovery_source")) and ($r.discovery_source | IN("cloudcontrol", "aws-api", "tagging-api") | not) then "Service \($svc) resource[\($i)] discovery_source must be cloudcontrol, aws-api, or tagging-api"
            else empty end) // empty
      end) // empty')
[[ -z "$err" ]] || fail "$err"

echo "==> Checking unmapped resources"
err=$(first_error "${JQ_DEFS}"'
  if (.unmapped_resources | type) != "array" then
    "unmapped_resources must be an array (use [] when every resource is catalogued)"
  else
    [.services[].resources[] | rkey] as $keys
    | first(.unmapped_resources | to_entries[] | .key as $i | .value as $u
      | if ($u | type) != "object" then "unmapped_resources[\($i)] must be an object"
        elif ([$u.resource_type, $u.arn, $u.region, $u.manual_checklist] | all(.[]; nonblank) | not) then
          "unmapped_resources[\($i)] needs non-blank resource_type, arn, region, and manual_checklist"
        elif ($u.reason | IN("not-in-catalogue", "tier-manual", "no-azure-equivalent") | not) then
          "unmapped_resources[\($i)].reason must be not-in-catalogue, tier-manual, or no-azure-equivalent"
        elif ($u | rkey) as $k | any($keys[]; . == $k) | not then
          "unmapped_resources[\($i)] \($u.arn) is not present in services; record every discovered resource in services"
        else empty end) // empty
  end')
[[ -z "$err" ]] || fail "$err"

echo "==> Checking discovery coverage"
err=$(first_error "${JQ_DEFS}"'
  def nonneg_int: type == "number" and . >= 0 and . == floor;
  .coverage as $c
  | ([.services[].resources | length] | add // 0) as $total
  | if ($c | type) != "object" then "coverage must be an object"
    elif ($c.tagging_api_resource_count | nonneg_int | not) or ($c.inventoried_count | nonneg_int | not) then
      "coverage.tagging_api_resource_count and coverage.inventoried_count must be non-negative integers"
    elif ($c.excluded | type) != "array" or ($c.enumeration_gaps | type) != "array" then
      "coverage.excluded and coverage.enumeration_gaps must be arrays"
    elif ($c.enumeration_gaps | length) > 0 then
      "coverage.enumeration_gaps is not empty; Phase 1 is BLOCKED until enumeration completes"
    elif any($c.excluded[]; (type != "object") or (.arn | nonblank | not) or (.reason | nonblank | not)) then
      "coverage.excluded entries need non-blank arn and reason"
    elif ($c.inventoried_count + ($c.excluded | length)) != $c.tagging_api_resource_count then
      "coverage: inventoried_count + excluded (\($c.inventoried_count + ($c.excluded | length))) != tagging_api_resource_count (\($c.tagging_api_resource_count))"
    elif $c.inventoried_count > $total then
      "coverage.inventoried_count (\($c.inventoried_count)) exceeds resources in services (\($total))"
    else empty end')
[[ -z "$err" ]] || fail "$err"

if [[ -f "${CATALOGUE_PATH}" ]]; then
  echo "==> Checking catalogue routing: ${CATALOGUE_PATH}"
  if ! jq -e '.services | type == "object"' "${CATALOGUE_PATH}" >/dev/null 2>&1; then
    fail "Service catalogue is not valid JSON with a services object: ${CATALOGUE_PATH}"
  fi
  err=$(jq -r --slurpfile cat "${CATALOGUE_PATH}" "${JQ_DEFS}"'
    $cat[0] as $c
    | [.unmapped_resources[] | rkey] as $unmapped
    | first(.services[] | .service_type as $st | .resources[]
      | (.resource_type // $st) as $t
      | select($t | type == "string" and test("^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$"))
      | ($t | split("::")[0:2] | join("::")) as $p
      | $c.services[$p] as $e
      | (if $e == null then "not-in-catalogue"
         elif (($e.resource_types[$t].tier // $e.tier) == "manual") then "tier-manual"
         else empty end) as $why
      | rkey as $k
      | select(any($unmapped[]; . == $k) | not)
      | "\($t) resource \($k) is \($why) but missing from unmapped_resources") // empty' "${INVENTORY_PATH}")
  [[ -z "$err" ]] || fail "$err"
else
  echo "⚠️  Service catalogue not found (${CATALOGUE_PATH}); skipping catalogue routing check" >&2
fi

service_count=$(jq '.services | keys | length' "${INVENTORY_PATH}")
resource_count=$(jq '[.services[]?.resources | length] | add // 0' "${INVENTORY_PATH}")
unmapped_count=$(jq '.unmapped_resources | length' "${INVENTORY_PATH}")
region_count=$(jq '.aws_regions_scanned | length' "${INVENTORY_PATH}")

echo "✅ Inventory valid: ${service_count} services, ${resource_count} total resources, ${unmapped_count} unmapped, ${region_count} regions scanned"
exit 0
