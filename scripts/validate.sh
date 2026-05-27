#!/usr/bin/env bash
# Validates the SCOUT marketplace structure.
# Requires: jq (preinstalled on GitHub runners and most systems)
set -euo pipefail

REPO_ROOT="${SCOUT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
ERRORS=0

error() {
  echo "  ❌ $1"
  ERRORS=$((ERRORS + 1))
}

# --- marketplace.json ---

MARKETPLACE="$REPO_ROOT/.github/plugin/marketplace.json"

if [[ ! -f "$MARKETPLACE" ]]; then
  error "Missing .github/plugin/marketplace.json"
  echo ""
  echo "❌ Validation failed with $ERRORS error(s)."
  exit 1
fi

if ! jq empty "$MARKETPLACE" 2>/dev/null; then
  error "marketplace.json is not valid JSON"
  echo ""
  echo "❌ Validation failed with $ERRORS error(s)."
  exit 1
fi

NAME=$(jq -r '.name // empty' "$MARKETPLACE")
if [[ -z "$NAME" ]]; then
  error "marketplace.json: missing \"name\" field"
fi

PLUGIN_COUNT=$(jq -r '.plugins | length' "$MARKETPLACE")
if [[ "$PLUGIN_COUNT" -eq 0 ]]; then
  error "marketplace.json: \"plugins\" array is empty"
  echo ""
  echo "❌ Validation failed with $ERRORS error(s)."
  exit 1
fi

# --- each plugin entry ---

for i in $(seq 0 $((PLUGIN_COUNT - 1))); do
  PLUGIN_NAME=$(jq -r ".plugins[$i].name // empty" "$MARKETPLACE")
  PLUGIN_SOURCE=$(jq -r ".plugins[$i].source // empty" "$MARKETPLACE")

  if [[ -z "$PLUGIN_NAME" ]]; then
    error "plugins[$i]: missing \"name\""
  fi
  if [[ -z "$PLUGIN_SOURCE" ]]; then
    error "${PLUGIN_NAME:-plugins[$i]}: missing \"source\""
    continue
  fi

  # Validate dependencies reference existing plugins
  DEP_COUNT=$(jq -r ".plugins[$i].dependencies // [] | length" "$MARKETPLACE")
  if [[ "$DEP_COUNT" -gt 0 ]]; then
    for j in $(seq 0 $((DEP_COUNT - 1))); do
      DEP_NAME=$(jq -r ".plugins[$i].dependencies[$j]" "$MARKETPLACE")
      DEP_EXISTS=$(jq -r --arg dep "$DEP_NAME" '.plugins[] | select(.name == $dep) | .name // empty' "$MARKETPLACE")
      if [[ -z "$DEP_EXISTS" ]]; then
        error "$PLUGIN_NAME: dependency \"$DEP_NAME\" not found in marketplace"
      fi
      if [[ "$DEP_NAME" == "$PLUGIN_NAME" ]]; then
        error "$PLUGIN_NAME: cannot depend on itself"
      fi
    done
  fi

  # Validate source plugin exists (under plugins/)
  PLUGIN_SRC_DIR="$REPO_ROOT/plugins/$PLUGIN_NAME"
  if [[ ! -d "$PLUGIN_SRC_DIR" ]]; then
    error "$PLUGIN_NAME: source directory does not exist: plugins/$PLUGIN_NAME"
    continue
  fi

  # Validate dist output exists
  PLUGIN_DIR="$REPO_ROOT/$PLUGIN_SOURCE"
  if [[ ! -d "$PLUGIN_DIR" ]]; then
    error "$PLUGIN_NAME: dist directory does not exist: $PLUGIN_SOURCE (run ./scripts/build.sh)"
    continue
  fi

  # Validate plugin.json
  PLUGIN_JSON="$PLUGIN_DIR/plugin.json"
  if [[ ! -f "$PLUGIN_JSON" ]]; then
    error "$PLUGIN_NAME: missing plugin.json"
  elif ! jq empty "$PLUGIN_JSON" 2>/dev/null; then
    error "$PLUGIN_NAME: plugin.json is not valid JSON"
  else
    for FIELD in name description version; do
      VAL=$(jq -r ".$FIELD // empty" "$PLUGIN_JSON")
      if [[ -z "$VAL" ]]; then
        error "$PLUGIN_NAME/plugin.json: missing \"$FIELD\""
      fi
    done

    # Validate plugin README
    if [[ ! -f "$PLUGIN_DIR/README.md" ]]; then
      error "$PLUGIN_NAME: missing README.md"
    fi

    # Validate agents dir if referenced
    AGENTS_PATH=$(jq -r '.agents // empty' "$PLUGIN_JSON")
    if [[ -n "$AGENTS_PATH" ]]; then
      AGENTS_DIR="$PLUGIN_DIR/$AGENTS_PATH"
      if [[ ! -d "$AGENTS_DIR" ]]; then
        error "$PLUGIN_NAME: agents directory does not exist: $AGENTS_PATH"
      else
        AGENT_COUNT=$(find "$AGENTS_DIR" -name '*.agent.md' | wc -l | tr -d ' ')
        if [[ "$AGENT_COUNT" -eq 0 ]]; then
          error "$PLUGIN_NAME: agents directory is empty"
        fi
        for AGENT_FILE in "$AGENTS_DIR"/*.agent.md; do
          [[ -f "$AGENT_FILE" ]] || continue
          BASENAME=$(basename "$AGENT_FILE")
          if ! head -20 "$AGENT_FILE" | grep -q '^name:'; then
            error "$PLUGIN_NAME/agents/$BASENAME: missing \"name\" in frontmatter"
          fi
          if ! head -20 "$AGENT_FILE" | grep -q '^description:'; then
            error "$PLUGIN_NAME/agents/$BASENAME: missing \"description\" in frontmatter"
          fi
        done
      fi
    fi

    # Validate MCP config if referenced
    MCP_PATH=$(jq -r '.mcpServers // empty' "$PLUGIN_JSON")
    if [[ -n "$MCP_PATH" ]]; then
      MCP_FILE="$PLUGIN_DIR/$MCP_PATH"
      if [[ ! -f "$MCP_FILE" ]]; then
        error "$PLUGIN_NAME: MCP config does not exist: $MCP_PATH"
      elif ! jq empty "$MCP_FILE" 2>/dev/null; then
        error "$PLUGIN_NAME: $MCP_PATH is not valid JSON"
      elif [[ $(jq -r '.mcpServers // empty' "$MCP_FILE") == "" ]]; then
        error "$PLUGIN_NAME: $MCP_PATH missing \"mcpServers\" key"
      fi
    fi
  fi

  # Validate shared skills directories
  SKILLS_COUNT=$(jq -r ".plugins[$i].skills | length" "$MARKETPLACE")
  for j in $(seq 0 $((SKILLS_COUNT - 1))); do
    SKILLS_PATH=$(jq -r ".plugins[$i].skills[$j]" "$MARKETPLACE")
    SKILLS_DIR="$REPO_ROOT/$SKILLS_PATH"
    if [[ ! -d "$SKILLS_DIR" ]]; then
      error "$PLUGIN_NAME: skills directory does not exist: $SKILLS_PATH"
      continue
    fi
    for SKILL_DIR in "$SKILLS_DIR"/*/; do
      [[ -d "$SKILL_DIR" ]] || continue
      SKILL_NAME=$(basename "$SKILL_DIR")
      SKILL_MD="$SKILL_DIR/SKILL.md"
      if [[ ! -f "$SKILL_MD" ]]; then
        error "$PLUGIN_NAME: $SKILLS_PATH/$SKILL_NAME/SKILL.md missing"
        continue
      fi
      if ! head -20 "$SKILL_MD" | grep -q '^name:'; then
        error "$PLUGIN_NAME: $SKILLS_PATH/$SKILL_NAME/SKILL.md missing \"name\" in frontmatter"
      fi
      if ! head -20 "$SKILL_MD" | grep -q '^description:'; then
        error "$PLUGIN_NAME: $SKILLS_PATH/$SKILL_NAME/SKILL.md missing \"description\" in frontmatter"
      fi
    done
  done
done

echo ""
if [[ "$ERRORS" -eq 0 ]]; then
  echo "✅ Marketplace validation passed."
else
  echo "❌ Validation failed with $ERRORS error(s)."
  exit 1
fi
