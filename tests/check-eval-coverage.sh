#!/usr/bin/env bash
# Check that every changed skill or agent file has at least one eval task tagged
# skill:<name> or agent:<name>, and that every new skill directory ships an eval.yaml.
# Usage: bash tests/check-eval-coverage.sh [<base-ref>]
#   <base-ref> defaults to $EVAL_COVERAGE_BASE, then origin/$GITHUB_BASE_REF, then origin/dev.
# Called by eval.yml on PRs (checkout must use fetch-depth: 0 so the base ref exists).
# Exits 1 when coverage is missing or the diff base cannot be resolved in CI.

set -euo pipefail

EVALS_DIR="tests/evals/cloud-avengers"
BASE_REF="${1:-${EVAL_COVERAGE_BASE:-}}"
if [[ -z "$BASE_REF" ]]; then
  if [[ -n "${GITHUB_BASE_REF:-}" ]]; then
    BASE_REF="origin/${GITHUB_BASE_REF}"
  else
    BASE_REF="origin/dev"
  fi
fi

if ! git rev-parse --verify --quiet "${BASE_REF}^{commit}" > /dev/null; then
  if [[ -n "${GITHUB_BASE_REF:-}" ]]; then
    git fetch --no-tags --quiet origin "${GITHUB_BASE_REF}:refs/remotes/origin/${GITHUB_BASE_REF}" || true
  fi
fi
if ! git rev-parse --verify --quiet "${BASE_REF}^{commit}" > /dev/null; then
  if [[ -n "${CI:-}" ]]; then
    echo "❌ Cannot resolve diff base '$BASE_REF'. Use actions/checkout with fetch-depth: 0."
    exit 1
  fi
  echo "⚠️  Diff base '$BASE_REF' not found locally; nothing to compare (local run only)."
  exit 0
fi

CHANGED=$(git diff --name-only "${BASE_REF}...HEAD" -- 'skills/*/SKILL.md' 'agents/*.agent.md')
# Include uncommitted local edits when run outside CI.
if [[ -z "${CI:-}" ]]; then
  CHANGED=$(printf '%s\n%s\n%s\n' "$CHANGED" \
    "$(git diff --name-only HEAD -- 'skills/*/SKILL.md' 'agents/*.agent.md')" \
    "$(git ls-files --others --exclude-standard -- 'skills/*/SKILL.md' 'agents/*.agent.md')" | sort -u)
fi

PASS=0
MISSING=()

while IFS= read -r file; do
  [[ -z "$file" || ! -f "$file" ]] && continue
  case "$file" in
    skills/*/SKILL.md)
      name=$(echo "$file" | cut -d'/' -f2)
      tag="skill:${name}"
      if [[ ! -f "$EVALS_DIR/skills/${name}/eval.yaml" ]]; then
        echo "  ❌ $file: missing $EVALS_DIR/skills/${name}/eval.yaml"
        MISSING+=("$file")
        continue
      fi
      ;;
    agents/*.agent.md)
      name=$(basename "$file" .agent.md)
      tag="agent:${name}"
      ;;
    *) continue ;;
  esac
  if grep -RIlq -- "- ${tag}\$" "$EVALS_DIR/tasks" 2>/dev/null; then
    echo "  ✅ $file: eval coverage found ($tag)"
    PASS=$((PASS + 1))
  else
    echo "  ❌ $file: no eval task tagged $tag"
    MISSING+=("$file")
  fi
done <<< "$CHANGED"

echo ""
echo "Coverage: $PASS covered, ${#MISSING[@]} missing (base: $BASE_REF)"

if [[ ${#MISSING[@]} -gt 0 ]]; then
  echo ""
  echo "Add eval tasks in $EVALS_DIR/tasks/ tagged skill:<skill-name> or agent:<agent-name>,"
  echo "an eval.yaml under $EVALS_DIR/skills/<skill-name>/, and scorecard rows."
  exit 1
fi
