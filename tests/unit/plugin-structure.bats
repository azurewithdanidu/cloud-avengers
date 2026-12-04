#!/usr/bin/env bats
# Structural validation tests for the plugin layout
# Ensures all required files exist and have valid content before merge

REPO_ROOT="$BATS_TEST_DIRNAME/../.."

@test "plugin.json exists and has required fields" {
  FILE="$REPO_ROOT/.claude-plugin/plugin.json"
  [ -f "$FILE" ]
  run bash -c "jq -e '.name and .version and .description and .author' '$FILE' > /dev/null 2>&1"
  [ "$status" -eq 0 ]
}

@test "plugin.json version matches semver format" {
  FILE="$REPO_ROOT/.claude-plugin/plugin.json"
  run bash -c "jq -r '.version' '$FILE' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$'"
  [ "$status" -eq 0 ]
}

@test "README version matches the canonical plugin version" {
  VERSION=$(jq -r '.version' "$REPO_ROOT/.claude-plugin/plugin.json")
  run grep -F "**Version:** $VERSION " "$REPO_ROOT/README.md"
  [ "$status" -eq 0 ]
}

@test "README migration slash commands resolve to the shipped command" {
  run grep -oE '/run-migration[A-Za-z0-9_-]*' "$REPO_ROOT/README.md"
  [ "$status" -eq 0 ]
  while IFS= read -r command; do
    [ -f "$REPO_ROOT/commands/${command#/}.md" ]
  done <<< "$output"
}

@test "migration entry points require a region without an implicit default" {
  for file in commands/run-migration.md agents/migration-project-manager.agent.md; do
    run grep -E '^\| .*AWS Region.*required|^\| `aws_region`.*required' "$REPO_ROOT/$file"
    [ "$status" -eq 0 ]
    run grep -F 'ap-southeast-2' "$REPO_ROOT/$file"
    [ "$status" -eq 1 ]
  done
}

@test "all 10 agent files exist" {
  for agent in \
    "aws-discovery.agent.md" \
    "azure-architect.agent.md" \
    "azure-deployer.agent.md" \
    "code-refactor.agent.md" \
    "deployment-validation.agent.md" \
    "iac-transformation.agent.md" \
    "migration-project-manager.agent.md" \
    "pipeline-builder-agent.agent.md" \
    "skill-evolution-engine.agent.md" \
    "skill-generator-agent.agent.md"; do
    [ -f "$REPO_ROOT/agents/$agent" ]
  done
}

@test "run-migration command exists and has agent field" {
  FILE="$REPO_ROOT/commands/run-migration.md"
  [ -f "$FILE" ]
  run grep -q "^agent:" "$FILE"
  [ "$status" -eq 0 ]
}

@test "all skill files are named SKILL.md" {
  FAIL=0
  while IFS= read -r f; do
    basename "$f" | grep -q "^SKILL\.md$" || { echo "WRONG NAME: $f"; FAIL=1; }
  done < <(find "$REPO_ROOT/skills" -name "*.md" ! -path "*/scripts/*" ! -path "*/references/*" ! -path "*/steps/*")
  [ "$FAIL" -eq 0 ]
}

@test "all skill SKILL.md files have required frontmatter fields" {
  FAIL=0
  while IFS= read -r f; do
    for field in "name:" "description:"; do
      grep -q "^$field" "$f" || { echo "MISSING $field in $f"; FAIL=1; }
    done
  done < <(find "$REPO_ROOT/skills" -name "SKILL.md")
  [ "$FAIL" -eq 0 ]
}

@test "skill scripts have an owning skill and non-empty dual implementations" {
  while IFS= read -r script; do
    skill_dir=$(dirname "$(dirname "$script")")
    [ -f "$skill_dir/SKILL.md" ]
    [ -s "${script%.*}.sh" ]
    [ -s "${script%.*}.ps1" ]
  done < <(find "$REPO_ROOT/skills" -path "*/scripts/*" \( -name "*.sh" -o -name "*.ps1" \))
}

@test "no stale .github/agents paths in agents/ files" {
  run bash -c "grep -r '\.github/agents' '$REPO_ROOT/agents/' 2>/dev/null || true"
  [ -z "$output" ]
}

@test "no stale .github/skills paths in agents/ files" {
  run bash -c "grep -r '\.github/skills' '$REPO_ROOT/agents/' 2>/dev/null || true"
  [ -z "$output" ]
}

# ---------------------------------------------------------------------------
# Helpers for the cross-file assertions below
# ---------------------------------------------------------------------------

# Print a Markdown file without its leading YAML front matter, CRs removed.
body_without_frontmatter() {
  tr -d '\r' < "$1" | awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {fm=0; next} !fm'
}

# Print the entries of an agent's front-matter tools: list, one per line.
agent_tools() {
  tr -d '\r' < "$1" | awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && /^tools:/' \
    | sed -E 's/^tools:[[:space:]]*\[//; s/\][[:space:]]*$//' | tr ',' '\n' \
    | sed -E "s/^[[:space:]]*['\"]?//; s/['\"]?[[:space:]]*$//" | sed '/^$/d'
}

@test "run-migration command and prompt bodies are identical and set no default region (S-04)" {
  CMD="$REPO_ROOT/commands/run-migration.md"
  PROMPT="$REPO_ROOT/.github/prompts/run-migration.prompt.md"
  [ -f "$CMD" ]
  [ -f "$PROMPT" ]
  run diff <(body_without_frontmatter "$CMD") <(body_without_frontmatter "$PROMPT")
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  for file in "$CMD" "$PROMPT"; do
    run grep -inE 'ap-southeast-2|australiaeast|region[^|.]{0,40}defaults? to|default (the )?(deployment |azure |aws )?region to' "$file"
    [ "$status" -eq 1 ] || { echo "Default region in $file: $output"; false; }
  done
}

@test "every agent declares tools: and has a Skills section (S-08)" {
  FAIL=0
  for f in "$REPO_ROOT"/agents/*.agent.md; do
    grep -q '^tools:' "$f" || { echo "MISSING tools: in $f"; FAIL=1; }
    grep -q '^## Skills' "$f" || { echo "MISSING ## Skills in $f"; FAIL=1; }
  done
  [ "$FAIL" -eq 0 ]
}

@test "every MCP server prefix in agent tools exists in .mcp.json (M-03)" {
  MCP="$REPO_ROOT/.mcp.json"
  [ -f "$MCP" ]
  KEYS=$(jq -r '(.mcpServers // .servers // {}) | keys[]' "$MCP")
  [ -n "$KEYS" ]
  FAIL=0
  for f in "$REPO_ROOT"/agents/*.agent.md; do
    while IFS= read -r tool; do
      case "$tool" in
        mermaidchart.*|ms-python.*) continue ;;
        mcp__plugin_cloud-avengers_*)
          server=${tool#mcp__plugin_cloud-avengers_}
          server=${server%%__*}
          ;;
        mcp__*) continue ;;
        */*) server=${tool%%/*} ;;
        *) continue ;;   # built-in tool
      esac
      grep -qxF "$server" <<< "$KEYS" || { echo "$(basename "$f"): '$tool' uses server '$server' not in .mcp.json"; FAIL=1; }
    done < <(agent_tools "$f")
  done
  [ "$FAIL" -eq 0 ]
}

@test "every SKILL.md has name equal to its directory and a 'Use when' description (S-07)" {
  FAIL=0
  for dir in "$REPO_ROOT"/skills/*/; do
    skill=$(basename "$dir")
    f="$dir/SKILL.md"
    [ -f "$f" ] || { echo "MISSING SKILL.md in skills/$skill"; FAIL=1; continue; }
    name=$(tr -d '\r' < "$f" | awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && /^name:/ {sub(/^name:[[:space:]]*/, ""); gsub(/["'"'"']/, ""); print; exit}')
    [ "$name" = "$skill" ] || { echo "skills/$skill: name '$name' does not match directory"; FAIL=1; }
    desc=$(tr -d '\r' < "$f" | awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && /^description:/ {p=1} p && fm {print} fm && p && /^[a-z-]+:/ && !/^description:/ {exit}')
    grep -qi 'use when' <<< "$desc" || { echo "skills/$skill: description lacks 'Use when'"; FAIL=1; }
  done
  [ "$FAIL" -eq 0 ]
}

@test "every skill referenced in an agent Skills table exists (S-03, C-11)" {
  FAIL=0
  for f in "$REPO_ROOT"/agents/*.agent.md; do
    while IFS= read -r path; do
      [ -f "$REPO_ROOT/$path" ] || { echo "$(basename "$f"): Skills table references missing $path"; FAIL=1; }
    done < <(tr -d '\r' < "$f" | awk '/^## Skills/ {s=1; next} s && /^#{1,2} / {s=0} s' | grep -oE 'skills/[a-z0-9-]+/SKILL\.md' | sort -u)
  done
  [ "$FAIL" -eq 0 ]
}

@test "every pipeline phase has a phase-delegation reference file (C-01)" {
  FAIL=0
  for phase in 1 2 3a 3b 3c 3d 4; do
    compgen -G "$REPO_ROOT/skills/phase-delegation/references/phase${phase}-*.md" > /dev/null \
      || { echo "MISSING skills/phase-delegation/references/phase${phase}-*.md"; FAIL=1; }
  done
  [ "$FAIL" -eq 0 ]
}

@test "skill count matches plugin.json description and README" {
  COUNT=$(find "$REPO_ROOT/skills" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
  run bash -c "jq -r '.description' '$REPO_ROOT/.claude-plugin/plugin.json' | grep -oE '[0-9]+ skills' | grep -oE '[0-9]+'"
  [ "$status" -eq 0 ]
  [ "$output" = "$COUNT" ] || { echo "plugin.json says $output skills; skills/ has $COUNT"; false; }
  README_COUNTS=$(grep -oE '\*{0,2}[0-9]+ skills' "$REPO_ROOT/README.md" | grep -oE '[0-9]+' | sort -u)
  [ -n "$README_COUNTS" ]
  [ "$README_COUNTS" = "$COUNT" ] || { echo "README skill counts: $README_COUNTS; skills/ has $COUNT"; false; }
}
