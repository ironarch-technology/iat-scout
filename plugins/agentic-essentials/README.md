# Agentic Essentials

Agent pipeline for VA development — plan, implement, test, review, document, and write PRs.

## Pipeline

Agents hand off to each other automatically. The planner determines the path, and each agent can escalate back when issues are found.

```mermaid
flowchart TD
    P[🗺️ Planner]
    I[⚙️ Implementer]
    T[🧪 Tester]
    R[🔍 Reviewer]
    D[📝 Documenter]
    PR[📦 PR Writer]

    P -- "New feature" --> I
    P -- "Review PR" --> R
    I -- "Code complete" --> T
    T -- "Code bug found" --> I
    T -- "All green" --> R
    R -- "Fixes needed" --> I
    R -- "PR too large" --> I
    R -- "CI failing" --> T
    R -- "Approved" --> D
    D -- "Docs complete" --> PR
```

## Agents

| Agent | Description |
|-------|-------------|
| **planner** | Gathers context, determines task type, produces spec or review plan |
| **implementer** | Implements code changes to spec — never writes tests or docs |
| **tester** | Writes, runs, and debugs tests — owns the full testing lifecycle |
| **reviewer** | Final quality gate — adapts behavior for own vs. external PRs |
| **documenter** | Captures reusable patterns as instructions and skills |
| **pr_writer** | Creates draft PRs using the repo's official template |

## Dependencies

These agents invoke skills from the **essentials** plugin by name. Install both plugins for full functionality.
