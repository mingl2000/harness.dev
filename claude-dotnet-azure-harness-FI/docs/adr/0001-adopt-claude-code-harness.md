# 0001. Adopt the Claude Code harness for .NET on Azure

- Status: accepted
- Date: 2026-12-10

## Context
We build .NET services and PowerShell tooling on Windows and deploy to Azure. We want AI-assisted
development that is fast but verifiable, and that cannot touch production or our identities.
Azure sign-in is interactive and corporate (Connect-AzAccount with conditional access), so no
tool may sign in on our behalf.

## Decision
Use Claude Code with a committed `.claude/` configuration: a short CLAUDE.md, path-scoped rules,
skills for repeatable jobs (Function endpoints, Bicep what-if, App Insights triage), read-only
reviewer agents, and PowerShell 7 hooks for the rules with no exceptions: protected paths and
secrets, Azure guard (no sign-in, no production writes, ask before any other write), auto-format,
and a Stop-hook quality gate (`./build.ps1 check`). Azure access reuses the developer's own
Az PowerShell context; the Azure MCP server runs read-only. Production deploys only through the
`Infra deploy` workflow with a GitHub environment approval.

## Consequences
- "Done" means `./build.ps1 check` passes, enforced by the Stop hook and CI.
- Claude can read Azure as the signed-in developer (RBAC applies), never more.
- When the sign-in expires, Claude stops and asks; work continues after the human signs in.
- The enforced set (hooks, deny rules) stays small; preferences go in CLAUDE.md and rules.

## Alternatives considered
- Service principal for Claude: separate audit trail, but a long-lived secret on workstations
  and against corporate sign-in policy.
- Azure CLI as the primary tool: separate login from Connect-AzAccount, so two sign-ins.
- Prompt-only rules for Azure safety: not enforceable.
