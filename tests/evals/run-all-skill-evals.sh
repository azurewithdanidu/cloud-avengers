#!/usr/bin/env bash
# Run evals for all skill suites; continue past failures and summarize.
# Usage: bash tests/evals/run-all-skill-evals.sh [model]
# Exit 1 when any skill suite fails or is missing its eval.yaml.

set -uo pipefail

MODEL="${1:-}"
FAILED=()
PASSED=0

while IFS= read -r skill; do
  if [[ -n "$MODEL" ]]; then
    bash tests/evals/run-skill-eval.sh "$skill" "$MODEL"
  else
    bash tests/evals/run-skill-eval.sh "$skill"
  fi
  if [[ $? -eq 0 ]]; then
    PASSED=$((PASSED + 1))
  else
    FAILED+=("$skill")
  fi
done < <(ls -1 skills/*/SKILL.md | sed 's#skills/##;s#/SKILL.md##' | sort)

echo ""
echo "Skill eval suites: $PASSED passed, ${#FAILED[@]} failed"
if [[ ${#FAILED[@]} -gt 0 ]]; then
  printf '  - %s\n' "${FAILED[@]}"
  exit 1
fi
