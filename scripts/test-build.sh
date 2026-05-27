#!/usr/bin/env bash
# Tests for scripts/build.sh
# Creates temp fixture directories, runs the build, and asserts on output.
# Requires: jq
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PASS=0
FAIL=0
TMPDIR_BASE=""

# --- Helpers ---

setup_fixture() {
  TMPDIR_BASE=$(mktemp -d)
  export SCOUT_ROOT="$TMPDIR_BASE"
  mkdir -p "$TMPDIR_BASE/.github/plugin"
  mkdir -p "$TMPDIR_BASE/plugins"
  mkdir -p "$TMPDIR_BASE/skills"
}

teardown_fixture() {
  if [[ -n "$TMPDIR_BASE" && -d "$TMPDIR_BASE" ]]; then
    rm -rf "$TMPDIR_BASE"
  fi
  unset SCOUT_ROOT
}

pass() {
  echo "  ✅ $1"
  PASS=$((PASS + 1))
}

fail() {
  echo "  ❌ $1"
  FAIL=$((FAIL + 1))
}

assert_file_exists() {
  if [[ -f "$1" ]]; then
    pass "$2"
  else
    fail "$2 — file not found: $1"
  fi
}

assert_dir_exists() {
  if [[ -d "$1" ]]; then
    pass "$2"
  else
    fail "$2 — directory not found: $1"
  fi
}

assert_file_not_exists() {
  if [[ ! -f "$1" ]]; then
    pass "$2"
  else
    fail "$2 — file should not exist: $1"
  fi
}

assert_json_field() {
  local FILE="$1" QUERY="$2" EXPECTED="$3" DESC="$4"
  local ACTUAL
  ACTUAL=$(jq -r "$QUERY" "$FILE")
  if [[ "$ACTUAL" == "$EXPECTED" ]]; then
    pass "$DESC"
  else
    fail "$DESC — expected '$EXPECTED', got '$ACTUAL'"
  fi
}

assert_output_contains() {
  if echo "$1" | grep -q "$2"; then
    pass "$3"
  else
    fail "$3 — output did not contain '$2'"
  fi
}

assert_output_not_contains() {
  if echo "$1" | grep -q "$2"; then
    fail "$3 — output should not contain '$2'"
  else
    pass "$3"
  fi
}

# Create a minimal plugin source
create_plugin() {
  local NAME="$1"
  local DIR="$TMPDIR_BASE/plugins/$NAME"
  mkdir -p "$DIR"
  echo "{\"name\":\"$NAME\",\"description\":\"Test plugin\",\"version\":\"1.0.0\"}" > "$DIR/plugin.json"
  echo "# $NAME" > "$DIR/README.md"
}

# Cross-platform hash of all files in a directory
dir_hash() {
  if command -v md5sum &>/dev/null; then
    find "$1" -type f -exec md5sum {} \; | sort | md5sum | cut -d' ' -f1
  else
    find "$1" -type f -exec md5 -q {} \; | sort | md5 -q
  fi
}

# --- Tests ---

test_basic_copy() {
  echo ""
  echo "🧪 Test: basic copy (no dependencies)"
  setup_fixture

  create_plugin "alpha"
  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "alpha", "version": "1.0.0", "source": "./dist/alpha"}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_dir_exists "$TMPDIR_BASE/dist/alpha" "dist/alpha/ created"
  assert_file_exists "$TMPDIR_BASE/dist/alpha/plugin.json" "plugin.json copied"
  assert_file_exists "$TMPDIR_BASE/dist/alpha/README.md" "README.md copied"
  assert_json_field "$TMPDIR_BASE/dist/alpha/plugin.json" ".name" "alpha" "plugin name preserved"

  teardown_fixture
}

test_mcp_merge() {
  echo ""
  echo "🧪 Test: MCP server merge from dependency"
  setup_fixture

  # Create base plugin with MCP servers
  create_plugin "base"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  cat > "$TMPDIR_BASE/plugins/base/.mcp.json" <<'EOF'
{"mcpServers": {"my-server": {"type": "stdio", "command": "node", "args": ["mcp-servers/server.js"]}}}
EOF
  mkdir -p "$TMPDIR_BASE/plugins/base/mcp-servers"
  echo "// server code" > "$TMPDIR_BASE/plugins/base/mcp-servers/server.js"

  # Create dependent plugin (no MCP servers of its own)
  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_file_exists "$TMPDIR_BASE/dist/child/.mcp.json" ".mcp.json merged into child"
  assert_file_exists "$TMPDIR_BASE/dist/child/mcp-servers/server.js" "MCP server file copied"
  assert_json_field "$TMPDIR_BASE/dist/child/.mcp.json" ".mcpServers.\"my-server\".command" "node" "MCP server config correct"
  assert_json_field "$TMPDIR_BASE/dist/child/.mcp.json" ".mcpServers.\"my-server\".args[0]" "-e" "MCP server args transformed to -e"
  assert_json_field "$TMPDIR_BASE/dist/child/plugin.json" ".mcpServers" ".mcp.json" "mcpServers added to plugin.json"

  teardown_fixture
}

test_mcp_conflict_resolution() {
  echo ""
  echo "🧪 Test: authored MCP config wins on conflict"
  setup_fixture

  # Base has server-a
  create_plugin "base"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  cat > "$TMPDIR_BASE/plugins/base/.mcp.json" <<'EOF'
{"mcpServers": {"shared": {"type": "stdio", "command": "dep-cmd"}}}
EOF

  # Child has its own .mcp.json with same server name but different command
  create_plugin "child"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/child/plugin.json" > "$TMPDIR_BASE/plugins/child/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/child/plugin.json.tmp" "$TMPDIR_BASE/plugins/child/plugin.json"
  cat > "$TMPDIR_BASE/plugins/child/.mcp.json" <<'EOF'
{"mcpServers": {"shared": {"type": "stdio", "command": "my-cmd"}}}
EOF

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_json_field "$TMPDIR_BASE/dist/child/.mcp.json" ".mcpServers.shared.command" "my-cmd" "authored MCP config wins over dependency"

  teardown_fixture
}

test_agent_merge() {
  echo ""
  echo "🧪 Test: agent merge from dependency"
  setup_fixture

  # Base has agents
  create_plugin "base"
  jq '. + {"agents": "agents/"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  mkdir -p "$TMPDIR_BASE/plugins/base/agents"
  echo -e "---\nname: helper\ndescription: helps\n---" > "$TMPDIR_BASE/plugins/base/agents/helper.agent.md"

  # Child has its own agent + depends on base
  create_plugin "child"
  jq '. + {"agents": "agents/"}' "$TMPDIR_BASE/plugins/child/plugin.json" > "$TMPDIR_BASE/plugins/child/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/child/plugin.json.tmp" "$TMPDIR_BASE/plugins/child/plugin.json"
  mkdir -p "$TMPDIR_BASE/plugins/child/agents"
  echo -e "---\nname: worker\ndescription: works\n---" > "$TMPDIR_BASE/plugins/child/agents/worker.agent.md"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_file_exists "$TMPDIR_BASE/dist/child/agents/worker.agent.md" "child's own agent preserved"
  assert_file_exists "$TMPDIR_BASE/dist/child/agents/helper.agent.md" "base's agent merged in"

  teardown_fixture
}

test_agent_conflict() {
  echo ""
  echo "🧪 Test: authored agent wins on name conflict"
  setup_fixture

  create_plugin "base"
  jq '. + {"agents": "agents/"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  mkdir -p "$TMPDIR_BASE/plugins/base/agents"
  echo "dep version" > "$TMPDIR_BASE/plugins/base/agents/shared.agent.md"

  create_plugin "child"
  jq '. + {"agents": "agents/"}' "$TMPDIR_BASE/plugins/child/plugin.json" > "$TMPDIR_BASE/plugins/child/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/child/plugin.json.tmp" "$TMPDIR_BASE/plugins/child/plugin.json"
  mkdir -p "$TMPDIR_BASE/plugins/child/agents"
  echo "my version" > "$TMPDIR_BASE/plugins/child/agents/shared.agent.md"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  CONTENT=$(cat "$TMPDIR_BASE/dist/child/agents/shared.agent.md")
  if [[ "$CONTENT" == "my version" ]]; then
    pass "authored agent wins over dependency"
  else
    fail "authored agent wins over dependency — got '$CONTENT'"
  fi

  teardown_fixture
}

test_skill_merge() {
  echo ""
  echo "🧪 Test: plugin-local skill merge from dependency"
  setup_fixture

  create_plugin "base"
  jq '. + {"skills": "skills/"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  mkdir -p "$TMPDIR_BASE/plugins/base/skills/cool-skill"
  echo -e "---\nname: cool-skill\ndescription: cool\n---" > "$TMPDIR_BASE/plugins/base/skills/cool-skill/SKILL.md"

  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_file_exists "$TMPDIR_BASE/dist/child/skills/cool-skill/SKILL.md" "skill merged from dependency"

  teardown_fixture
}

test_version_drift_warning() {
  echo ""
  echo "🧪 Test: version drift warning"
  setup_fixture

  create_plugin "base"
  # Bump base to 2.0.0
  jq '.version = "2.0.0"' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"

  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "2.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  OUTPUT=$("$SCRIPT_DIR/build.sh" 2>&1)

  assert_output_contains "$OUTPUT" "consider bumping" "version drift warning emitted"

  teardown_fixture
}

test_no_version_drift_when_equal() {
  echo ""
  echo "🧪 Test: no warning when versions are equal"
  setup_fixture

  create_plugin "base"
  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  OUTPUT=$("$SCRIPT_DIR/build.sh" 2>&1)

  assert_output_not_contains "$OUTPUT" "consider bumping" "no version drift warning when equal"

  teardown_fixture
}

test_idempotency() {
  echo ""
  echo "🧪 Test: idempotency (two runs produce identical output)"
  setup_fixture

  create_plugin "base"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  cat > "$TMPDIR_BASE/plugins/base/.mcp.json" <<'EOF'
{"mcpServers": {"srv": {"type": "stdio", "command": "node"}}}
EOF

  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1
  HASH1=$(dir_hash "$TMPDIR_BASE/dist")

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1
  HASH2=$(dir_hash "$TMPDIR_BASE/dist")

  if [[ "$HASH1" == "$HASH2" ]]; then
    pass "two builds produce identical output"
  else
    fail "two builds produce different output"
  fi

  teardown_fixture
}

test_source_not_modified() {
  echo ""
  echo "🧪 Test: source plugins/ not modified by build"
  setup_fixture

  create_plugin "base"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/base/plugin.json" > "$TMPDIR_BASE/plugins/base/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/base/plugin.json.tmp" "$TMPDIR_BASE/plugins/base/plugin.json"
  cat > "$TMPDIR_BASE/plugins/base/.mcp.json" <<'EOF'
{"mcpServers": {"srv": {"type": "stdio", "command": "node"}}}
EOF

  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "base", "version": "1.0.0", "source": "./dist/base"},
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["base"]}
  ]
}
EOF

  # Snapshot source before build
  BEFORE=$(dir_hash "$TMPDIR_BASE/plugins")

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  AFTER=$(dir_hash "$TMPDIR_BASE/plugins")

  if [[ "$BEFORE" == "$AFTER" ]]; then
    pass "source plugins/ unchanged after build"
  else
    fail "source plugins/ was modified by build"
  fi

  teardown_fixture
}

test_missing_dependency() {
  echo ""
  echo "🧪 Test: missing dependency produces error"
  setup_fixture

  create_plugin "child"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "child", "version": "1.0.0", "source": "./dist/child", "dependencies": ["nonexistent"]}
  ]
}
EOF

  OUTPUT=$("$SCRIPT_DIR/build.sh" 2>&1 || true)

  assert_output_contains "$OUTPUT" "not found" "error on missing dependency"

  teardown_fixture
}

test_mcp_path_transform() {
  echo ""
  echo "🧪 Test: MCP server paths transformed for runtime"
  setup_fixture

  create_plugin "mylib"
  jq '. + {"mcpServers": ".mcp.json"}' "$TMPDIR_BASE/plugins/mylib/plugin.json" > "$TMPDIR_BASE/plugins/mylib/plugin.json.tmp"
  mv "$TMPDIR_BASE/plugins/mylib/plugin.json.tmp" "$TMPDIR_BASE/plugins/mylib/plugin.json"
  cat > "$TMPDIR_BASE/plugins/mylib/.mcp.json" <<'EOF'
{"mcpServers": {"viewer": {"type": "stdio", "command": "node", "args": ["mcp-servers/viewer.js"]}}}
EOF
  mkdir -p "$TMPDIR_BASE/plugins/mylib/mcp-servers"
  echo "// viewer" > "$TMPDIR_BASE/plugins/mylib/mcp-servers/viewer.js"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "mymarket",
  "plugins": [
    {"name": "mylib", "version": "1.0.0", "source": "./dist/mylib"}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  # args[0] should be -e (not the relative path)
  assert_json_field "$TMPDIR_BASE/dist/mylib/.mcp.json" ".mcpServers.viewer.args[0]" "-e" "args[0] is -e flag"

  # args[1] should contain the require() with marketplace and plugin names
  local REQUIRE_ARG
  REQUIRE_ARG=$(jq -r '.mcpServers.viewer.args[1]' "$TMPDIR_BASE/dist/mylib/.mcp.json")
  if echo "$REQUIRE_ARG" | grep -q "mymarket" && echo "$REQUIRE_ARG" | grep -q "mylib" && echo "$REQUIRE_ARG" | grep -q "mcp-servers/viewer.js"; then
    pass "require() path contains marketplace, plugin, and script path"
  else
    fail "require() path missing expected segments — got '$REQUIRE_ARG'"
  fi

  # npx commands should NOT be transformed
  jq '.mcpServers += {"fetcher": {"type": "stdio", "command": "npx", "args": ["-y", "some-pkg"]}}' \
    "$TMPDIR_BASE/plugins/mylib/.mcp.json" > "$TMPDIR_BASE/plugins/mylib/.mcp.json.tmp"
  mv "$TMPDIR_BASE/plugins/mylib/.mcp.json.tmp" "$TMPDIR_BASE/plugins/mylib/.mcp.json"

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_json_field "$TMPDIR_BASE/dist/mylib/.mcp.json" ".mcpServers.fetcher.args[0]" "-y" "npx command not transformed"

  teardown_fixture
}

test_dist_wiped_on_rebuild() {
  echo ""
  echo "🧪 Test: dist/ is wiped on rebuild (stale files removed)"
  setup_fixture

  create_plugin "alpha"

  cat > "$TMPDIR_BASE/.github/plugin/marketplace.json" <<'EOF'
{
  "name": "test",
  "plugins": [
    {"name": "alpha", "version": "1.0.0", "source": "./dist/alpha"}
  ]
}
EOF

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  # Plant a stale file in dist
  echo "stale" > "$TMPDIR_BASE/dist/alpha/stale.txt"

  "$SCRIPT_DIR/build.sh" > /dev/null 2>&1

  assert_file_not_exists "$TMPDIR_BASE/dist/alpha/stale.txt" "stale file removed on rebuild"

  teardown_fixture
}

# --- Run all tests ---

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  build.sh test suite"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

test_basic_copy
test_mcp_merge
test_mcp_conflict_resolution
test_agent_merge
test_agent_conflict
test_skill_merge
test_version_drift_warning
test_no_version_drift_when_equal
test_idempotency
test_source_not_modified
test_missing_dependency
test_mcp_path_transform
test_dist_wiped_on_rebuild

# --- Summary ---

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
TOTAL=$((PASS + FAIL))
echo "  $PASS/$TOTAL passed"
if [[ "$FAIL" -gt 0 ]]; then
  echo "  ❌ $FAIL test(s) failed"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 1
else
  echo "  ✅ All tests passed"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
fi
