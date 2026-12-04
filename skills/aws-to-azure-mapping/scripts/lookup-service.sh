#!/usr/bin/env bash
# Look up an AWS CloudFormation resource type in the service catalogue.
#
# Usage: lookup-service.sh [--catalogue <path>] <AWS::Service::Type>
#
# Prints one JSON object: the service defaults merged with the resource type overrides, plus
# resource_type, service_prefix and type_in_catalogue. When the prefix is known but the type is
# newer than the catalogue, type_in_catalogue is false and tier is forced to "manual".
#
# Exit codes:
#   0  found
#   1  runtime error (jq missing, catalogue unreadable)
#   2  usage error
#   3  service prefix not in the catalogue (route to the manual-migration checklist)
#
# Requires: jq.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOGUE="$SCRIPT_DIR/../references/service-catalogue.json"
RESOURCE_TYPE=""

usage() {
  echo "Usage: $(basename "$0") [--catalogue <path>] <AWS::Service::Type>" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --catalogue)
      [[ $# -ge 2 && -n "$2" ]] || { echo "ERROR: --catalogue needs a value" >&2; usage; exit 2; }
      CATALOGUE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "ERROR: unknown option: $1" >&2; usage; exit 2 ;;
    *)
      [[ -z "$RESOURCE_TYPE" ]] || { echo "ERROR: only one resource type is accepted" >&2; usage; exit 2; }
      RESOURCE_TYPE="$1"; shift ;;
  esac
done

if [[ -z "$RESOURCE_TYPE" ]]; then
  echo "ERROR: resource type is required" >&2
  usage
  exit 2
fi

if [[ ! "$RESOURCE_TYPE" =~ ^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$ ]]; then
  echo "ERROR: '$RESOURCE_TYPE' is not a CloudFormation resource type (expected AWS::Service::Type)" >&2
  exit 2
fi

command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required" >&2; exit 1; }
[[ -r "$CATALOGUE" ]] || { echo "ERROR: catalogue not readable: $CATALOGUE" >&2; exit 1; }

PREFIX="${RESOURCE_TYPE%::*}"

if ! jq -e --arg p "$PREFIX" '.services | has($p)' "$CATALOGUE" >/dev/null; then
  echo "UNKNOWN: service prefix $PREFIX is not in the catalogue; list $RESOURCE_TYPE in unmapped-resources.md and follow the manual-migration checklist" >&2
  exit 3
fi

jq --arg p "$PREFIX" --arg t "$RESOURCE_TYPE" '
  .services[$p] as $s
  | ($s.resource_types | has($t)) as $known
  | ($s | del(.resource_types))
    + ($s.resource_types[$t] // {})
    + (if $known then {} else {tier: "manual"} end)
    + {resource_type: $t, service_prefix: $p, type_in_catalogue: $known}
' "$CATALOGUE"
