# SCOUT

**Shared Copilot Operations, Utilities & Tools**

SCOUT is a curated marketplace of AI coding agent plugins — skills, agents, and MCP servers — distributed via VS Code and Copilot CLI's native plugin marketplace support. Compatible with GitHub Copilot, Claude Code, and other tools that support the agent plugin format.

## Quick Start

### VS Code

1. Open **Settings** (`⌘,`)
2. Search for **Chat › Plugins: Marketplaces**
3. Add `https://va.ghe.com/software/SCOUT` as a marketplace
4. Open the Extensions sidebar (`⇧⌘X`) and search `@agentPlugins` to browse and install plugins

https://va.ghe.com/user-attachments/assets/e8ae06f5-b1ba-4f3e-b278-03eff853e23b



### Copilot CLI

```bash
copilot plugin marketplace add https://va.ghe.com/software/SCOUT
copilot plugin marketplace browse scout
```

## Available Plugins

| Plugin | Description |
|--------|-------------|
| **essentials** | Core skills and MCP servers — CI debugging, PR writing, spec creation, architecture patterns, and more |
| **agentic-essentials** | Agent pipeline — plan, implement, test, review, document, and write PRs. Uses shared skills from essentials. |

## Plugin Structure

Each plugin follows the [agent plugin format](https://code.visualstudio.com/docs/copilot/customization/agent-plugins):

```
plugins/{plugin-name}/
├── plugin.json                         # Plugin manifest (name, description, version)
├── README.md                           # Plugin documentation (required)
├── .mcp.json                           # MCP server definitions (optional)
├── mcp-servers/                        # MCP server implementations (optional)
└── agents/*.agent.md                   # Specialized agent personas (optional)
```

## Project Structure

```
scout/
├── .github/
│   ├── plugin/marketplace.json         # Marketplace manifest
│   └── workflows/plugins.yml           # CI: test, validate, auto-build dist/
├── plugins/                            # Authored source (edit here)
│   ├── essentials/                     # Core plugin (skills + MCP servers)
│   │   ├── plugin.json
│   │   ├── README.md
│   │   ├── .mcp.json
│   │   └── mcp-servers/
│   └── agentic-essentials/             # Agent pipeline (uses shared skills)
│       ├── plugin.json
│       ├── README.md
│       └── agents/
├── dist/                               # Built output (auto-committed by CI on PRs)
│   ├── essentials/                     # Straight copy of source
│   └── agentic-essentials/             # Source + merged dependencies
├── skills/                             # Shared skills (referenced by plugins)
│   ├── ci-debugger/
│   ├── context-discovery/
│   ├── github-context-gathering/
│   ├── instruction-authoring/
│   ├── pr-writing/
│   ├── session-management/
│   ├── spec-creation/
│   └── visual-verification/
├── scripts/
│   ├── build.sh                        # Build dist/ from plugins/ + dependencies
│   └── validate.sh                     # Marketplace structure validation
├── AGENTS.md                           # Repo-level contributor guidelines
└── README.md
```

Skills live at the repo root so multiple plugins can reference them via the `skills` field in `marketplace.json`. This follows the same pattern as [github/copilot-plugins](https://github.com/github/copilot-plugins).

## Adding a Plugin

### 1. Create the plugin source

```bash
mkdir -p plugins/my-plugin
```

Add a `plugin.json` with required fields:

```json
{
  "name": "my-plugin",
  "description": "What this plugin does",
  "version": "1.0.0",
  "agents": "agents/",
  "mcpServers": ".mcp.json"
}
```

Only include `agents`, `mcpServers`, or `skills` fields for resources the plugin actually provides. Add a `README.md` (required by validation).

### 2. Register in marketplace.json

Add an entry to `.github/plugin/marketplace.json`:

```json
{
  "name": "my-plugin",
  "description": "What this plugin does",
  "version": "1.0.0",
  "source": "./dist/my-plugin",
  "skills": ["./skills"]
}
```

Note: `source` always points to `dist/`, not `plugins/`. The build step copies your source there.

### 3. Dependencies

If your plugin needs resources from another plugin (MCP servers, agents, plugin-local skills), declare it:

```json
{
  "name": "my-plugin",
  "source": "./dist/my-plugin",
  "dependencies": ["essentials"],
  "skills": ["./skills"]
}
```

When you run `./scripts/build.sh`, the build will:

- Copy your plugin source to `dist/my-plugin/`
- Merge resources from each dependency into the dist copy:
  - **MCP servers** — `.mcp.json` entries are deep-merged, `mcp-servers/` files are copied
  - **Agents** — `.agent.md` files are copied into the agents directory
  - **Plugin-local skills** — skill directories are copied
- Add `mcpServers` to `plugin.json` if inherited from a dependency
- **Your source in `plugins/` is never modified**

Conflict resolution: if your plugin and a dependency both define the same resource (e.g., same MCP server name, same skill directory, same agent file), **your plugin wins**. Dependencies fill in what's missing, they don't override what you've authored.

### 4. Build and validate

```bash
./scripts/build.sh       # Generate dist/ from plugins/ + dependencies
./scripts/validate.sh    # Validate marketplace structure
```

### 5. Commit

Commit your `plugins/` source. CI automatically builds and commits `dist/` to your PR branch.

## Development

### Build

```bash
./scripts/build.sh       # Regenerate dist/ (wipes and rebuilds)
```

### Validation

```bash
./scripts/validate.sh    # Marketplace structure validation (requires jq)
```

### Version bumping

When you change a plugin's source, bump its version in both `plugins/{name}/plugin.json` and `.github/plugin/marketplace.json`. The build script will warn if a dependent plugin's version falls behind its dependency — bump dependents too when their built output changes.

## License

[See LICENSE](LICENSE)
