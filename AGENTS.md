# AGENTS.md
For agents contributing to SCOUT (Shared Copilot Operations, Utilities & Tools).
Legend (from RFC2119): !=MUST, ~=SHOULD, ≉=SHOULD NOT, ⊗=MUST NOT, ?=MAY.

## Working Principles

**Do**
- !: Trunk-based development best practices
- !: Implement small, well-scoped changes that follow existing conventions
- !: Keep all tests and policy checks green. Test prior to PR
- !: Atomic commits, conventional commit format
- ~: Create simple, maintainable designs over clever abstractions

**Do Not**
- ⊗: Introduce secrets, tokens, credentials, or private keys in any form
- ⊗: Introduce new tools or services without explicit instruction or approval
- ⊗: Make large sweeping changes across many modules without explicit approval

## Architecture

This repo is a **plugin marketplace** — it hosts curated AI coding agent plugins distributed via VS Code and Copilot CLI's native plugin marketplace support.

### Marketplace manifest

`.github/plugin/marketplace.json` — the root manifest that lists all available plugins. Each plugin entry specifies a `source` directory and optional `skills` paths that resolve **relative to the repo root** (not the plugin source). This enables shared skills across plugins.

### Plugins (`plugins/`)

Each plugin has a `plugin.json` manifest with `name`, `description`, and `version`. Plugins may also declare:
- `agents` — path to a directory of `.agent.md` files
- `mcpServers` — path to a `.mcp.json` config file

Plugins can declare `dependencies` on other plugins in `marketplace.json`. The build step merges dependency resources into the dependent plugin's `dist/` output.

Current plugins:
- **essentials** — MCP servers (screenshot-viewer). No agents or skills of its own; skills come from the shared `skills/` directory.
- **agentic-essentials** — 6 agent pipeline files (planner, implementer, tester, reviewer, documenter, PR writer). Depends on `essentials` for MCP servers. Agents invoke skills by name.

### Shared skills (`skills/`)

8 skill directories at the repo root, each containing a `SKILL.md` with YAML frontmatter (`name`, `description` required). Referenced by both plugins via the `"skills": ["./skills"]` field in `marketplace.json`. Skills are deduplicated by name at install time (first-found-wins).

### Build (`scripts/build.sh`)

Shell script that builds `dist/` from `plugins/` source + dependency resolution (requires only `jq`):
- Copies each plugin source to `dist/<name>/`
- Merges MCP servers, skills, and agents from dependencies
- Authored content wins on conflict
- Warns when a dependent's version lags behind its dependency

Always edit in `plugins/`, never in `dist/`. Run `./scripts/build.sh` after changes.

### Validation (`scripts/validate.sh`)

Shell script that validates the full marketplace structure (requires only `jq`):
- `marketplace.json` — required fields, plugin entries, referenced paths exist
- `plugin.json` — name, description, version
- `SKILL.md` — name and description frontmatter
- `.agent.md` — name and description frontmatter
- `.mcp.json` — valid JSON with `mcpServers` key

## Key Conventions

- Build: `./scripts/build.sh` (generates `dist/` from `plugins/`)
- Validation: `./scripts/validate.sh` (requires `jq`)
- Edit source in `plugins/`, never edit `dist/` directly
- `dist/` is auto-built — CI commits it to PR branches after tests pass
- Naming: kebab-case files, kebab-case directories
- CI: `.github/workflows/plugins.yml` runs tests + validation, auto-commits dist/ on PRs
