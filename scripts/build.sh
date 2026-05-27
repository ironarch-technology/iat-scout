#!/usr/bin/env bash
# Builds plugins into dist/ by copying source and resolving dependencies.
# Source lives in plugins/ (never modified). Output goes to dist/ (always regenerated).
# Requires: jq
set -euo pipefail

REPO_ROOT="${SCOUT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
MARKETPLACE="$REPO_ROOT/.github/plugin/marketplace.json"
DIST_DIR="$REPO_ROOT/dist"
MARKETPLACE_NAME=$(jq -r '.name' "$MARKETPLACE")
WARNINGS=0
ERRORS=0

warn() {
  echo "  ⚠️  $1"
  WARNINGS=$((WARNINGS + 1))
}

error() {
  echo "  ❌ $1"
  ERRORS=$((ERRORS + 1))
}

info() {
  echo "  ℹ️  $1"
}

# Helper: look up a plugin field by name
plugin_field() {
  jq -r --arg name "$1" ".plugins[] | select(.name == \$name) | .$2 // empty" "$MARKETPLACE"
}

# Helper: transform relative MCP server paths to absolute require() calls.
# The Copilot plugin runtime doesn't resolve relative args from the plugin
# install directory, so we use node -e with require() + os.homedir() to
# construct the absolute path at runtime.
transform_mcp_paths() {
  local MCP_FILE="$1"
  local PLUGIN_NAME="$2"

  [[ -f "$MCP_FILE" ]] || return 0

  jq --arg mp "$MARKETPLACE_NAME" --arg pn "$PLUGIN_NAME" '
    .mcpServers |= with_entries(
      if .value.command == "node" and (.value.args[0] // "" | test("^[^-/]")) then
        .value.args = ["-e",
          "require(require(\u0027path\u0027).join(require(\u0027os\u0027).homedir(),\u0027.copilot\u0027,\u0027installed-plugins\u0027,\u0027\($mp)\u0027,\u0027\($pn)\u0027,\u0027\(.value.args[0])\u0027))"
        ] | del(.value.cwd)
      else
        .
      end
    )
  ' "$MCP_FILE" > "$MCP_FILE.tmp"
  mv "$MCP_FILE.tmp" "$MCP_FILE"
}

# --- Clean dist ---

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# --- Read marketplace ---

PLUGIN_COUNT=$(jq -r '.plugins | length' "$MARKETPLACE")

echo "🔨 Building $PLUGIN_COUNT plugin(s) into dist/"
echo ""

# --- Build each plugin ---

for i in $(seq 0 $((PLUGIN_COUNT - 1))); do
  NAME=$(jq -r ".plugins[$i].name" "$MARKETPLACE")
  SOURCE=$(jq -r ".plugins[$i].source" "$MARKETPLACE")
  VERSION=$(jq -r ".plugins[$i].version // \"0.0.0\"" "$MARKETPLACE")
  DEP_COUNT=$(jq -r ".plugins[$i].dependencies // [] | length" "$MARKETPLACE")

  # Source directory is always under plugins/
  PLUGIN_SRC="$REPO_ROOT/plugins/$NAME"
  PLUGIN_DIST="$DIST_DIR/$NAME"

  if [[ ! -d "$PLUGIN_SRC" ]]; then
    error "$NAME: source directory plugins/$NAME does not exist"
    continue
  fi

  # Step 1: Copy source to dist
  cp -r "$PLUGIN_SRC" "$PLUGIN_DIST"

  if [[ "$DEP_COUNT" -eq 0 ]]; then
    echo "📦 $NAME ($VERSION) — copied (no dependencies)"
    transform_mcp_paths "$PLUGIN_DIST/.mcp.json" "$NAME"
    continue
  fi

  echo "📦 $NAME ($VERSION) — resolving $DEP_COUNT dependency(ies)"

  for j in $(seq 0 $((DEP_COUNT - 1))); do
    DEP_NAME=$(jq -r ".plugins[$i].dependencies[$j]" "$MARKETPLACE")
    DEP_SRC="$REPO_ROOT/plugins/$DEP_NAME"
    DEP_JSON="$DEP_SRC/plugin.json"
    DEP_VERSION=$(plugin_field "$DEP_NAME" "version")

    if [[ ! -d "$DEP_SRC" ]]; then
      error "$NAME: dependency '$DEP_NAME' not found at plugins/$DEP_NAME"
      continue
    fi

    info "merging from $DEP_NAME ($DEP_VERSION)"

    # Version drift warning
    if [[ "$(printf '%s\n' "$VERSION" "$DEP_VERSION" | sort -V | tail -1)" == "$DEP_VERSION" && "$VERSION" != "$DEP_VERSION" ]]; then
      warn "$NAME ($VERSION) depends on $DEP_NAME ($DEP_VERSION) — consider bumping $NAME version"
    fi

    # --- Merge MCP servers ---
    DEP_MCP_PATH=$(jq -r '.mcpServers // empty' "$DEP_JSON")
    if [[ -n "$DEP_MCP_PATH" ]]; then
      DEP_MCP_FILE="$DEP_SRC/$DEP_MCP_PATH"
      if [[ -f "$DEP_MCP_FILE" ]]; then
        # Merge .mcp.json
        if [[ -f "$PLUGIN_DIST/.mcp.json" ]]; then
          # Authored .mcp.json exists — merge (authored wins on conflict)
          EXISTING=$(jq '.mcpServers // {}' "$PLUGIN_DIST/.mcp.json")
          DEP_SERVERS=$(jq '.mcpServers // {}' "$DEP_MCP_FILE")
          MERGED=$(echo '{}' | jq --argjson dep "$DEP_SERVERS" --argjson existing "$EXISTING" '$dep * $existing')
          echo "{\"mcpServers\": $MERGED}" | jq '.' > "$PLUGIN_DIST/.mcp.json"
        else
          cp "$DEP_MCP_FILE" "$PLUGIN_DIST/.mcp.json"
        fi

        # Add mcpServers to plugin.json if not present
        if [[ "$(jq -r '.mcpServers // empty' "$PLUGIN_DIST/plugin.json")" == "" ]]; then
          jq '. + {"mcpServers": ".mcp.json"}' "$PLUGIN_DIST/plugin.json" > "$PLUGIN_DIST/plugin.json.tmp"
          mv "$PLUGIN_DIST/plugin.json.tmp" "$PLUGIN_DIST/plugin.json"
        fi

        info "  merged .mcp.json"

        # Copy MCP server files
        if [[ -d "$DEP_SRC/mcp-servers" ]]; then
          mkdir -p "$PLUGIN_DIST/mcp-servers"
          for SERVER_FILE in "$DEP_SRC/mcp-servers"/*; do
            [[ -f "$SERVER_FILE" ]] || continue
            BASENAME=$(basename "$SERVER_FILE")
            TARGET="$PLUGIN_DIST/mcp-servers/$BASENAME"
            if [[ ! -f "$TARGET" ]]; then
              cp "$SERVER_FILE" "$TARGET"
              info "  copied mcp-servers/$BASENAME"
            fi
          done
        fi
      fi
    fi

    # --- Merge plugin-local skills ---
    DEP_SKILLS_PATH=$(jq -r '.skills // empty' "$DEP_JSON")
    if [[ -n "$DEP_SKILLS_PATH" ]]; then
      DEP_SKILLS_DIR="$DEP_SRC/$DEP_SKILLS_PATH"
      if [[ -d "$DEP_SKILLS_DIR" ]]; then
        mkdir -p "$PLUGIN_DIST/skills"
        for SKILL_SRC_DIR in "$DEP_SKILLS_DIR"/*/; do
          [[ -d "$SKILL_SRC_DIR" ]] || continue
          SKILL_NAME=$(basename "$SKILL_SRC_DIR")
          TARGET_SKILL="$PLUGIN_DIST/skills/$SKILL_NAME"
          if [[ ! -d "$TARGET_SKILL" ]]; then
            cp -r "$SKILL_SRC_DIR" "$TARGET_SKILL"
            info "  copied skills/$SKILL_NAME/"
          fi
        done
      fi
    fi

    # --- Merge agents ---
    DEP_AGENTS_PATH=$(jq -r '.agents // empty' "$DEP_JSON")
    if [[ -n "$DEP_AGENTS_PATH" ]]; then
      DEP_AGENTS_DIR="$DEP_SRC/$DEP_AGENTS_PATH"
      if [[ -d "$DEP_AGENTS_DIR" ]]; then
        AGENTS_PATH=$(jq -r '.agents // "agents/"' "$PLUGIN_DIST/plugin.json")
        mkdir -p "$PLUGIN_DIST/$AGENTS_PATH"
        for AGENT_FILE in "$DEP_AGENTS_DIR"/*.agent.md; do
          [[ -f "$AGENT_FILE" ]] || continue
          BASENAME=$(basename "$AGENT_FILE")
          TARGET="$PLUGIN_DIST/$AGENTS_PATH/$BASENAME"
          if [[ ! -f "$TARGET" ]]; then
            cp "$AGENT_FILE" "$TARGET"
            info "  copied agents/$BASENAME"
          fi
        done
      fi
    fi
  done

  # Transform MCP server paths for runtime
  transform_mcp_paths "$PLUGIN_DIST/.mcp.json" "$NAME"

  echo ""
done

# --- Summary ---

echo ""
if [[ "$ERRORS" -gt 0 ]]; then
  echo "❌ Build failed with $ERRORS error(s)."
  exit 1
elif [[ "$WARNINGS" -gt 0 ]]; then
  echo "✅ Build complete with $WARNINGS warning(s)."
else
  echo "✅ Build complete."
fi
