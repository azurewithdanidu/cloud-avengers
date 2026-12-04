#!/usr/bin/env bash
# resolve-avm-version.sh - Print the latest published version of an AVM Bicep module.
#
# Usage:   ./resolve-avm-version.sh <module-path>
#   <module-path> is one of:
#     storage/storage-account                    (resource module, avm/res/ implied)
#     res/storage/storage-account                (explicit resource module)
#     ptn/authorization/resource-role-assignment (pattern module)
#     avm/res/web/site                           (full path)
#
# Output:  The latest version from the module CHANGELOG, e.g. "0.33.3"
# Exit:    0 success, 1 fetch failure or no version found, 2 usage error.
# Read-only: performs one HTTPS GET against raw.githubusercontent.com.

set -euo pipefail

usage() {
  echo "Usage: $0 <module-path>  (e.g. storage/storage-account or ptn/authorization/role-assignment)" >&2
  exit 2
}

[[ $# -eq 1 ]] || usage
INPUT="$1"
[[ "$INPUT" == -* ]] && usage

MODULE="${INPUT#avm/}"
case "$MODULE" in
  res/*|ptn/*|utl/*) ;;
  *) MODULE="res/${MODULE}" ;;
esac

if ! [[ "$MODULE" =~ ^(res|ptn|utl)/[a-z0-9-]+/[a-z0-9-]+(/[a-z0-9-]+)*$ ]]; then
  echo "ERROR: Invalid module path '${INPUT}'. Use lowercase segments such as storage/storage-account." >&2
  exit 2
fi

CHANGELOG_URL="https://raw.githubusercontent.com/Azure/bicep-registry-modules/main/avm/${MODULE}/CHANGELOG.md"

echo "Fetching CHANGELOG for avm/${MODULE} ..." >&2

if ! CONTENT=$(curl -fsSL "${CHANGELOG_URL}" 2>/dev/null); then
  echo "ERROR: Could not fetch ${CHANGELOG_URL}" >&2
  echo "  Check the module path in the AVM index: https://azure.github.io/Azure-Verified-Modules/indexes/bicep/" >&2
  exit 1
fi

# The first "## X.Y.Z" heading is the latest release.
VERSION=$(printf '%s\n' "${CONTENT}" | tr -d '\r' | awk '/^## [0-9]+\.[0-9]+\.[0-9]+/ { sub(/^## /, ""); split($0, a, /[^0-9.]/); print a[1]; exit }')

if [[ -z "${VERSION}" ]]; then
  echo "ERROR: No version heading found in CHANGELOG for avm/${MODULE}" >&2
  exit 1
fi

echo "${VERSION}"
