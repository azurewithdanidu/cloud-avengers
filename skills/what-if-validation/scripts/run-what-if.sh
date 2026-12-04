#!/usr/bin/env bash
# Pre-deployment validation for every grouped Bicep orchestrator file (main.<group>.bicep):
# syntax, ARM validation (subscription scope), what-if dry-run, regional availability,
# policy check, and quota check. Read-only: it never creates or changes Azure resources.
# Usage: run-what-if.sh --location <azure-region> --environment <dev|staging|prod>
#          [--bicep-root <path>] [--subscription <id>] [--resource-group <rg>]
#          [--output-dir <dir>]   (default outputs/deployment-validation; Phase 3d uses
#                                  outputs/deployment/what-if)
#          [--group <name>]       validate only main.<name>.bicep (Phase 3d runs this
#                                  right before deploying each group)
#          [--no-defer]           treat missing dependencies as BLOCKED instead of DEFERRED
#
# DEFERRED: on a first deployment, later groups reference resource groups or resources
# that earlier groups create. When validate or what-if fails only with
# ResourceGroupNotFound, ResourceNotFound, or ParentResourceNotFound, the group is
# reported DEFERRED (exit 0) so it can be previewed again right before it is deployed.
# Phase 3d deploy mode passes --group <name> --no-defer, so a missing dependency then blocks.
#
# NOTE: There is no single main.bicep. Every main.<group>.bicep discovered under
#       --bicep-root is validated independently with subscription-scope commands
#       (az deployment sub ...), because every group file declares
#       targetScope = 'subscription' and creates its own resource group
#       (rg-<workload>-<group>-<env>-<regionAbbr>). --location is the Azure region
#       collected by the orchestrator; there is no default. --resource-group is optional
#       and only narrows the policy summary to one existing resource group; by default
#       policy and quota checks run at subscription scope.
#
# Outputs:
#   <output-dir>/what-if-<group>-<env>.json  (one per group)
#   <output-dir>/what-if-report.md           (combined summary)
# Nothing is written next to the templates (bicep build uses --stdout).
# Exits 1 if any BLOCKING condition is found.

set -euo pipefail

LOCATION=""
RESOURCE_GROUP=""
ENVIRONMENT=""
BICEP_ROOT="outputs/bicep-templates"
SUBSCRIPTION=""
OUT_DIR="outputs/deployment-validation"
ONLY_GROUP=""
ALLOW_DEFER=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --location)        LOCATION="$2";       shift 2 ;;
    --resource-group)  RESOURCE_GROUP="$2"; shift 2 ;;
    --environment)     ENVIRONMENT="$2";    shift 2 ;;
    --bicep-root)      BICEP_ROOT="$2";     shift 2 ;;
    --subscription)    SUBSCRIPTION="$2";   shift 2 ;;
    --output-dir)      OUT_DIR="$2";        shift 2 ;;
    --group)           ONLY_GROUP="$2";     shift 2 ;;
    --no-defer)        ALLOW_DEFER=0;       shift ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

[[ -z "$LOCATION" ]]       && { echo "ERROR: --location is required (the Azure region from the task plan; no default)"; exit 1; }
[[ -z "$ENVIRONMENT" ]]    && { echo "ERROR: --environment is required (dev|staging|prod)"; exit 1; }
[[ "$ENVIRONMENT" =~ ^(dev|staging|prod)$ ]] || { echo "ERROR: --environment must be dev, staging, or prod"; exit 1; }

REPORT_FILE="$OUT_DIR/what-if-report.md"
mkdir -p "$OUT_DIR"

GROUP_FILES=()
while IFS= read -r -d '' f; do
  GROUP_FILES+=("$f")
done < <(find "$BICEP_ROOT" -maxdepth 1 -name "main.*.bicep" -print0 2>/dev/null || true)

if [[ "${#GROUP_FILES[@]}" -eq 0 ]]; then
  echo "ERROR: No main.*.bicep group files found under '$BICEP_ROOT'."
  exit 1
fi

if [[ -n "$ONLY_GROUP" ]]; then
  [[ -f "$BICEP_ROOT/main.$ONLY_GROUP.bicep" ]] || { echo "ERROR: --group $ONLY_GROUP: no main.$ONLY_GROUP.bicep under '$BICEP_ROOT'"; exit 2; }
  GROUP_FILES=("$BICEP_ROOT/main.$ONLY_GROUP.bicep")
  REPORT_FILE="$OUT_DIR/what-if-report-$ONLY_GROUP.md"
fi

SUB_ARGS=()
[[ -n "$SUBSCRIPTION" ]] && SUB_ARGS=(--subscription "$SUBSCRIPTION")

BLOCKING=0
WARNINGS=0
DEFERRED=0
REPORT_LINES=()
GROUP_NAMES=()

step()    { echo; echo "==> $1"; }
pass()    { echo "  [PASS]    $1"; REPORT_LINES+=("- [x] PASS: $1"); }
warn()    { echo "  [WARN]    $1"; REPORT_LINES+=("- [ ] WARN: $1"); WARNINGS=$((WARNINGS + 1)); }
block()   { echo "  [BLOCKED] $1"; REPORT_LINES+=("- [ ] BLOCKED: $1"); BLOCKING=$((BLOCKING + 1)); }
defer()   { echo "  [DEFERRED] $1"; REPORT_LINES+=("- [ ] DEFERRED: $1"); DEFERRED=$((DEFERRED + 1)); }
MISSING_DEP_RE='ResourceGroupNotFound|ResourceNotFound|ParentResourceNotFound'

# block_or_defer <group> <message> <cli output>
block_or_defer() {
  if [[ "$ALLOW_DEFER" -eq 1 ]] && grep -qE "$MISSING_DEP_RE" <<< "$3"; then
    defer "$1 - depends on resources another group creates; preview again right before this group is deployed"
  else
    block "$2"
  fi
}

norm_region() { tr '[:upper:]' '[:lower:]' | tr -d ' '; }
TARGET_REGION=$(printf '%s' "$LOCATION" | norm_region)
TYPES_CHECKED=" "

# check_region_availability <what-if.json> <group>
# Blocks when a resource type the group creates is not offered in --location.
check_region_availability() {
  local file="$1" group="$2" ns rtype locations
  while read -r ns rtype; do
    [[ -z "$ns" || "$TYPES_CHECKED" == *" $ns/$rtype "* ]] && continue
    TYPES_CHECKED+="$ns/$rtype "
    if ! locations=$(az provider show --namespace "$ns" "${SUB_ARGS[@]}" \
        --query "resourceTypes[?resourceType=='$rtype'].locations | [0]" -o json 2>/dev/null); then
      warn "$group - could not read regional availability for $ns/$rtype"
      continue
    fi
    locations=$(printf '%s' "$locations" | jq -r '.[]?' 2>/dev/null | norm_region || true)
    if [[ -z "$locations" ]] || grep -qxE "global|$TARGET_REGION" <<< "$locations"; then
      continue
    fi
    block "$group - $ns/$rtype is not available in $LOCATION"
  done < <(jq -r '[.properties.changes[]? | select(.changeType=="Create") | .resourceId
      | select(test("/providers/")) | (split("/providers/") | last | split("/")) as $p
      | "\($p[0]) \([$p[1:] | to_entries[] | select(.key % 2 == 0) | .value] | join("/"))"]
      | unique[]' "$file" 2>/dev/null)
}

for MAIN_BICEP in "${GROUP_FILES[@]}"; do
  GROUP_FNAME=$(basename "$MAIN_BICEP")
  GROUP=$(echo "$GROUP_FNAME" | sed -E 's/^main\.(.+)\.bicep$/\1/')
  GROUP_NAMES+=("$GROUP")
  PARAM_FILE="$BICEP_ROOT/parameters/$ENVIRONMENT/$GROUP.bicepparam"
  WHATIF_FILE="$OUT_DIR/what-if-$GROUP-$ENVIRONMENT.json"

  step "Group: $GROUP ($GROUP_FNAME)"

  if [[ ! -f "$PARAM_FILE" ]]; then
    warn "$GROUP — no parameter file at parameters/$ENVIRONMENT/$GROUP.bicepparam; skipping"
    continue
  fi

  # ── Scope gate ───────────────────────────────────────────────────────────
  if ! grep -q "targetScope *= *'subscription'" "$MAIN_BICEP" 2>/dev/null; then
    block "$GROUP — targetScope = 'subscription' not found in $GROUP_FNAME. Every group file must be subscription-scoped."
    continue
  fi
  pass "$GROUP — subscription-scoped"

  # ── Bicep syntax ─────────────────────────────────────────────────────────
  az bicep restore --file "$MAIN_BICEP" --force &>/dev/null
  if ! az bicep build --file "$MAIN_BICEP" --stdout >/dev/null; then
    block "$GROUP — az bicep build FAILED — fix syntax errors first"
    continue
  fi
  pass "$GROUP — az bicep build"

  # ── ARM validation ───────────────────────────────────────────────────────
  if ! VALIDATE_OUT=$(az deployment sub validate \
      --location "$LOCATION" \
      --template-file "$MAIN_BICEP" \
      --parameters "$PARAM_FILE" \
      "${SUB_ARGS[@]}" \
      --output json 2>&1); then
    block_or_defer "$GROUP" "$GROUP — ARM validation failed — run manually for details" "$VALIDATE_OUT"
    continue
  fi
  pass "$GROUP — az deployment sub validate"

  # ── What-if dry run (fails closed) ───────────────────────────────────────
  if ! WHATIF_ERR=$(az deployment sub what-if \
      --location "$LOCATION" \
      --template-file "$MAIN_BICEP" \
      --parameters "$PARAM_FILE" \
      --no-pretty-print \
      --output json \
      "${SUB_ARGS[@]}" 2>&1 >"$WHATIF_FILE"); then
    block_or_defer "$GROUP" "$GROUP - az deployment sub what-if failed: ${WHATIF_ERR:-no output}" "$WHATIF_ERR"
    continue
  fi
  # The CLI returns changes at the top level; normalise to .properties.changes for every consumer.
  if NORMALISED=$(jq 'if (.properties.changes? | type) == "array" then . elif (.changes? | type) == "array" then . + {properties: ((.properties // {}) + {changes: .changes})} else . end' "$WHATIF_FILE" 2>/dev/null); then
    printf '%s\n' "$NORMALISED" >"$WHATIF_FILE"
  fi
  echo "  Saved to $WHATIF_FILE"

  if ! jq -e '.properties.changes | type == "array"' "$WHATIF_FILE" &>/dev/null; then
    block "$GROUP - what-if output is not valid JSON with properties.changes; review $WHATIF_FILE"
    continue
  fi

  BLOCKS_BEFORE=$BLOCKING
  DELETES=$(jq -r '.properties.changes[] | select(.changeType=="Delete") | select(.resourceId | test("storageAccounts|vaults|servers|namespaces|databaseAccounts|redis")) | .resourceId' "$WHATIF_FILE")
  while IFS= read -r rid; do
    [[ -n "$rid" ]] && block "$GROUP - Delete on data resource: $rid"
  done <<< "$DELETES"

  PUBLIC=$(jq -r '.properties.changes[] | select(.changeType=="Create" or .changeType=="Modify") | select([.delta[]? | select((.path | test("publicNetworkAccess")) and .after == "Enabled")] | length > 0) | .resourceId' "$WHATIF_FILE")
  while IFS= read -r rid; do
    [[ -n "$rid" ]] && block "$GROUP - publicNetworkAccess re-enabled on: $rid"
  done <<< "$PUBLIC"

  check_region_availability "$WHATIF_FILE" "$GROUP"

  NEW_COUNT=$(jq '[.properties.changes[] | select(.changeType=="Create")] | length' "$WHATIF_FILE")
  MOD_COUNT=$(jq '[.properties.changes[] | select(.changeType=="Modify")] | length' "$WHATIF_FILE")
  [[ "$NEW_COUNT" -gt 0 ]] && warn "$GROUP - $NEW_COUNT new resource(s) will be created (review expected)"
  [[ "$MOD_COUNT" -gt 0 ]] && warn "$GROUP - $MOD_COUNT resource(s) will be modified (review expected)"
  [[ "$BLOCKING" -eq "$BLOCKS_BEFORE" ]] && pass "$GROUP - no blocking conditions found in what-if output"
done

# ── Policy compliance (subscription scope by default) ────────────────────────
POLICY_SCOPE=(); POLICY_LABEL="subscription"
[[ -n "$RESOURCE_GROUP" ]] && { POLICY_SCOPE=(--resource-group "$RESOURCE_GROUP"); POLICY_LABEL="$RESOURCE_GROUP"; }
step "Policy compliance check ($POLICY_LABEL)"
NON_COMPLIANT=$(az policy state summarize ${POLICY_SCOPE[@]+"${POLICY_SCOPE[@]}"} "${SUB_ARGS[@]}" --output json 2>/dev/null \
  | jq '.results.nonCompliantResources // 0' 2>/dev/null || echo 0)
if [[ "$NON_COMPLIANT" -gt 0 && -n "$RESOURCE_GROUP" ]]; then
  block "$NON_COMPLIANT non-compliant resource(s) in $RESOURCE_GROUP; check for Deny-effect policies before deploying"
elif [[ "$NON_COMPLIANT" -gt 0 ]]; then
  warn "$NON_COMPLIANT non-compliant resource(s) in the subscription; Deny policies are enforced by az deployment sub validate above"
else
  pass "Policy compliance ($POLICY_LABEL): 0 non-compliant resources"
fi

# ── Quota spot-check (subscription scope, target region) ─────────────────────
step "Quota spot-checks ($LOCATION)"
STOR_COUNT=$(az storage account list "${SUB_ARGS[@]}" \
  --query "length([?location=='$TARGET_REGION'])" -o tsv 2>/dev/null || echo 0)
[[ "$STOR_COUNT" =~ ^[0-9]+$ ]] || STOR_COUNT=0
if [[ "$STOR_COUNT" -ge 240 ]]; then
  warn "Storage account count in $LOCATION is $STOR_COUNT; approaching the 250 per region per subscription limit"
else
  pass "Storage account count in $LOCATION: $STOR_COUNT (limit 250 per region per subscription)"
fi

# ── Write combined report ──────────────────────────────────────────────────────
STATUS="PASS"
[[ "$BLOCKING" -eq 0 && "$WARNINGS" -gt 0 ]] && STATUS="PASS (with warnings)"
[[ "$BLOCKING" -eq 0 && "$DEFERRED" -gt 0 ]] && STATUS="PASS ($DEFERRED group(s) DEFERRED until dependencies are deployed)"
[[ "$BLOCKING" -gt 0 ]] && STATUS="BLOCKED"

{
  echo "# What-If Validation Report — $ENVIRONMENT"
  echo ""
  echo "**Date:** $(date -u '+%Y-%m-%d')"
  echo "**Environment:** $ENVIRONMENT"
  echo "**Location:** $LOCATION"
  echo "**Policy scope:** $POLICY_LABEL"
  echo "**Groups validated:** $(IFS=', '; echo "${GROUP_NAMES[*]}")"
  echo "**Status:** $STATUS"
  echo ""
  echo "## Checks"
  echo ""
  for line in "${REPORT_LINES[@]}"; do echo "$line"; done
  echo ""
  echo "## What-If Output"
  echo "Saved per group to: $OUT_DIR/what-if-<group>-$ENVIRONMENT.json"
} > "$REPORT_FILE"

echo ""
echo "Report written to $REPORT_FILE"

if [[ "$BLOCKING" -gt 0 ]]; then
  echo "RESULT: $BLOCKING BLOCKING condition(s) — deployment must not proceed"
  exit 1
fi
echo "RESULT: Validation PASSED ($WARNINGS warning(s), $DEFERRED deferred group(s))"

