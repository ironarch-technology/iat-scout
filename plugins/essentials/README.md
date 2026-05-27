# Essentials

Core skills and MCP servers for VA development.

## Skills

| Skill | Description |
|-------|-------------|
| **ci-debugger** | Diagnoses and fixes CI/CD pipeline failures — reads GitHub Actions logs, identifies root causes, and suggests fixes. Requires `gh` CLI and GitHub MCP. |
| **context-discovery** | Detects the target repo and identifies the specific application or module being worked on from git changes, open files, or ticket URLs. |
| **github-context-gathering** | Fetches GitHub resources (PRs, issues, commits) and recursively resolves all linked content. Uses `gh` CLI or GitHub MCP — never fetches URLs directly. |
| **instruction-authoring** | Creates or updates app/module-specific Copilot instruction files in host repos. Provides templates for vets-website (React) and vets-api (Rails). |
| **pr-writing** | Creates pull requests from session context — finds the repo's PR template, maps session data to template sections, and opens a draft PR via GitHub MCP. |
| **session-management** | Manages persistent session state (`session.md`) across agent invocations. Tracks timeline of agent activity, decisions, and handoff notes. |
| **spec-creation** | Generates structured implementation specs to document work, track decisions, and facilitate handoffs between agents or sessions. |
| **visual-verification** | Writes temporary Cypress screenshot tests to visually confirm UI changes. Runs tests, views screenshots via MCP, and iterates until correct. |

## MCP Servers

| Server | Type | Description |
|--------|------|-------------|
| **github** | HTTP | GitHub API access via Copilot |
| **fetch** | stdio | Web page fetching |
| **screenshot-viewer** | stdio | Screenshot viewing and analysis |
