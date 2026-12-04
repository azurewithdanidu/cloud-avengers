#!/usr/bin/env bash
# Validate every grouped Bicep orchestrator file (main.*.bicep) and optionally run
# subscription-scope what-if for each matching environment/group parameter file.
# Usage: validate-bicep.sh [--bicep-root <path>] [--environment <dev|staging|prod>] [--location <region>] [--subscription <id>]
#
# --environment is optional. If omitted, what-if dry runs are skipped (syntax-only).
# Syntax-only runs use the Azure CLI (`az bicep`) when present, otherwise the standalone
# Bicep CLI (`bicep`). What-if always needs the Azure CLI. Nothing is deployed.
# --location is required when --environment is supplied (subscription-scope what-if).
# There is no single main.bicep — every main.<group>.bicep is validated independently.
# Exits 1 if any check fails.

set -euo pipefail

BICEP_ROOT="outputs/bicep-templates"
ENVIRONMENT=""
LOCATION=""
SUBSCRIPTION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bicep-root)   BICEP_ROOT="$2";   shift 2 ;;
    --environment)  ENVIRONMENT="$2";  shift 2 ;;
    --location)     LOCATION="$2";     shift 2 ;;
    --subscription) SUBSCRIPTION="$2"; shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

GROUP_FILES=()
while IFS= read -r -d '' f; do
  GROUP_FILES+=("$f")
done < <(find "$BICEP_ROOT" -maxdepth 1 -name "main.*.bicep" -print0 2>/dev/null || true)

if [[ "${#GROUP_FILES[@]}" -eq 0 ]]; then
  echo "ERROR: No main.*.bicep group files found under '$BICEP_ROOT'. Adjust --bicep-root."
  exit 1
fi

SUB_ARGS=()
[[ -n "$SUBSCRIPTION" ]] && SUB_ARGS=(--subscription "$SUBSCRIPTION")

if command -v az >/dev/null 2>&1; then
  HAVE_AZ=1
  BICEP_CLI="az bicep"
  bicep_restore() { az bicep restore --file "$1" --force; }
  bicep_build()   { az bicep build --file "$1" --stdout; }
elif command -v bicep >/dev/null 2>&1; then
  HAVE_AZ=0
  BICEP_CLI="bicep"
  bicep_restore() { bicep restore "$1" --force; }
  bicep_build()   { bicep build "$1" --stdout; }
else
  echo "ERROR: Neither the Azure CLI (az) nor the Bicep CLI (bicep) is on PATH."
  exit 1
fi

ERRORS=0

pass() { echo "  [PASS] $1"; }
fail() { echo "  [FAIL] $1"; ERRORS=$((ERRORS + 1)); }

# ── Step 1: Restore AVM modules for every group file ──────────────────────────
echo ""
echo "==> Restoring AVM module cache for ${#GROUP_FILES[@]} group file(s)"
for gf in "${GROUP_FILES[@]}"; do
  if bicep_restore "$gf" 2>&1; then
    pass "$BICEP_CLI restore — $(basename "$gf")"
  else
    fail "$BICEP_CLI restore failed for $(basename "$gf")"
  fi
done

# ── Step 2: Build (syntax-check) every group file ─────────────────────────────
echo ""
echo "==> Building (syntax-checking) every main.*.bicep group file"
for gf in "${GROUP_FILES[@]}"; do
  fname=$(basename "$gf")
  if build_err=$(bicep_build "$gf" 2>&1 >/dev/null); then
    pass "$fname"
  else
    fail "$fname"
    printf '%s\n' "$build_err"
  fi
done

# ── Step 3: What-if for each group's parameter file in the target environment ─
if [[ -n "$ENVIRONMENT" ]]; then
  if [[ -z "$LOCATION" ]]; then
    echo "ERROR: --location is required when --environment is supplied (subscription-scope what-if)."
    exit 1
  fi
  if [[ "$HAVE_AZ" -ne 1 ]]; then
    echo "ERROR: --environment (what-if) requires the Azure CLI (az) on PATH."
    exit 1
  fi

  PARAMS_DIR="$BICEP_ROOT/parameters/$ENVIRONMENT"
  echo ""
  echo "==> Running subscription-scope what-if for each group in '$ENVIRONMENT'"

  PARAM_FILES=()
  while IFS= read -r -d '' f; do
    PARAM_FILES+=("$f")
  done < <(find "$PARAMS_DIR" -name "*.bicepparam" -print0 2>/dev/null || true)

  for gf in "${GROUP_FILES[@]}"; do
    group_name=$(basename "$gf" .bicep)
    group_name="${group_name#main.}"
    [[ -s "$PARAMS_DIR/$group_name.bicepparam" ]] || fail "$group_name — missing or empty parameter file in $PARAMS_DIR"
  done

  if [[ "${#PARAM_FILES[@]}" -eq 0 ]]; then
    fail "No .bicepparam files found under $PARAMS_DIR"
  else
    for pf in "${PARAM_FILES[@]}"; do
      group_name=$(basename "$pf" .bicepparam)
      group_bicep="$BICEP_ROOT/main.$group_name.bicep"

      if [[ ! -f "$group_bicep" ]]; then
        fail "$group_name — no matching main.$group_name.bicep found for parameters/$ENVIRONMENT/$(basename "$pf")"
        continue
      fi

      echo -n "  what-if: $group_name ... "
      if ! WHATIF_OUT=$(az deployment sub what-if \
          --location "$LOCATION" \
          --template-file "$group_bicep" \
          --parameters "$pf" \
          --no-pretty-print \
          --output json \
          "${SUB_ARGS[@]}"); then
        fail "what-if failed for $group_name"
        continue
      fi
      # The CLI returns changes at the top level; normalise to .properties.changes.
      WHATIF_OUT=$(echo "$WHATIF_OUT" | jq 'if (.properties.changes? | type) == "array" then . elif (.changes? | type) == "array" then . + {properties: ((.properties // {}) + {changes: .changes})} else . end' 2>/dev/null || echo "$WHATIF_OUT")

      if echo "$WHATIF_OUT" | jq -e '
        (.properties.changes | type == "array") and
        all(.properties.changes[]; (.changeType | type == "string") and (.resourceId | type == "string"))
      ' >/dev/null; then
        BLOCKING=$(echo "$WHATIF_OUT" | jq -r \
          '[.properties.changes[]? | select(.changeType=="Delete") | select(.resourceId | test("storageAccounts|vaults|servers|namespaces|databaseAccounts"))] | length')
        if [[ "$BLOCKING" -gt 0 ]]; then
          fail "$group_name — BLOCKING DELETE on data resource(s)"
          echo "$WHATIF_OUT" | jq -r \
            '.properties.changes[]? | select(.changeType=="Delete") | select(.resourceId | test("storageAccounts|vaults|servers|namespaces|databaseAccounts")) | "    DELETE: \(.resourceId)"'
        else
          pass "$group_name — no blocking changes"
        fi
      else
        fail "$group_name — invalid what-if JSON or missing changes array"
      fi
    done
  fi
else
  echo ""
  echo "  --environment not supplied — skipping what-if dry runs"
fi

# ── Result ─────────────────────────────────────────────────────────────────────
echo ""
if [[ "$ERRORS" -gt 0 ]]; then
  echo "RESULT: $ERRORS check(s) FAILED"
  exit 1
fi
echo "RESULT: All Bicep validation checks PASSED"

