#!/usr/bin/env bash
# Run NVIDIA SkillSpector scan on every prompt surface of the plugin:
# skills/, agents/, commands/, and .github/prompts/ by default.
# Produces one merged JSON report and one merged SARIF report.
# Usage: run-skillspector-scan.sh
# Env vars consumed:
#   SKILL_PATHS   space-separated roots to scan (default: "skills agents commands .github/prompts")
#   SKILL_PATH    legacy single root; used only when SKILL_PATHS is unset
#   JSON_OUTPUT, SARIF_OUTPUT
#
# SkillSpector exits 1 when it finds security findings; that is its normal
# behavior. The threshold gate is handled by check-skillspector-threshold.sh.
# This script exits non-zero only if SkillSpector failed to produce output.

set -uo pipefail   # intentionally no -e: scanner exits 1 on findings

if [[ -n "${SKILL_PATHS:-}" ]]; then
  read -r -a ROOTS <<< "$SKILL_PATHS"
elif [[ -n "${SKILL_PATH:-}" ]]; then
  ROOTS=("$SKILL_PATH")
else
  ROOTS=(skills agents commands .github/prompts)
fi
JSON_OUTPUT="${JSON_OUTPUT:-skillspector.json}"
SARIF_OUTPUT="${SARIF_OUTPUT:-skillspector.sarif}"

WORK_DIR=".skillspector-parts"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

json_parts=()
sarif_parts=()
for root in "${ROOTS[@]}"; do
  if [[ ! -d "$root" ]]; then
    echo "  SKIP: $root (not present)"
    continue
  fi
  part="$WORK_DIR/$(echo "$root" | tr '/.' '__')"

  echo "Running SkillSpector JSON scan on $root..."
  skillspector scan "$root" --format json --output "$part.json" --no-llm || true
  if [[ ! -f "$part.json" ]]; then
    echo "ERROR: SkillSpector failed to produce JSON output for $root; check install and flags"
    exit 1
  fi
  json_parts+=("$part.json")

  echo "Running SkillSpector SARIF scan on $root..."
  skillspector scan "$root" --format sarif --output "$part.sarif" --no-llm || true
  if [[ -f "$part.sarif" ]]; then
    sarif_parts+=("$part.sarif")
  else
    echo "  WARN: SARIF output not produced for $root (non-blocking)"
  fi
done

if [[ ${#json_parts[@]} -eq 0 ]]; then
  echo "ERROR: none of the scan roots exist: ${ROOTS[*]}"
  exit 1
fi

# Merge: concatenate findings arrays; keep the first report's other fields.
jq -s '(.[0] // {}) + {findings: [.[] | .findings[]?]}' "${json_parts[@]}" > "$JSON_OUTPUT"
echo "  JSON report: $JSON_OUTPUT ($(jq '.findings | length' "$JSON_OUTPUT") findings across ${#json_parts[@]} roots)"

if [[ ${#sarif_parts[@]} -gt 0 ]]; then
  jq -s '{"$schema": .[0]["$schema"], version: .[0].version, runs: [.[] | .runs[]?]}' "${sarif_parts[@]}" > "$SARIF_OUTPUT"
  echo "  SARIF report: $SARIF_OUTPUT"
fi

rm -rf "$WORK_DIR"
echo "Scan complete."
