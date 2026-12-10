# Using the Claude Code harness for .NET on Azure

This guide explains how to set up and use the harness on Windows with Azure: daily work in Claude
Code, Azure access through your own `Connect-AzAccount` sign-in, infrastructure with Bicep, CI,
unattended runs, and how to adapt it. It is the Claude Code sibling of the Copilot .NET harness:
same build script, sample app, PowerShell hooks and feature-list workflow, plus Azure.

1. [The idea in one paragraph](#1-the-idea-in-one-paragraph)
2. [First-time setup](#2-first-time-setup)
3. [Azure sign-in: how Claude uses your Connect-AzAccount](#3-azure-sign-in-how-claude-uses-your-connect-azaccount)
4. [Daily workflow](#4-daily-workflow)
5. [CI, pull requests and production deploys](#5-ci-pull-requests-and-production-deploys)
6. [Long-running and unattended work](#6-long-running-and-unattended-work)
7. [The components, one by one](#7-the-components-one-by-one)
8. [Models and cost](#8-models-and-cost)
9. [Adapting the template](#9-adapting-the-template)
10. [Troubleshooting](#10-troubleshooting)
11. [How this template was checked](#11-how-this-template-was-checked)

## 1. The idea in one paragraph

Claude does its best work when it knows your commands and conventions, has one command that says
"done", and runs inside guard rails it cannot talk its way past. So: `CLAUDE.md` and
`.claude/rules/` hold what Claude can't infer; `./build.ps1 check` is the single definition of
done (the Stop hook and CI run the same command); and a handful of PowerShell hooks enforce the
rules with no exceptions. For Azure the rules are: **you** sign in, Claude never does; Claude reads
with your identity (so your RBAC applies); it may preview anything with what-if, may change
non-production only after you confirm, and never changes production. Production goes through a
gated GitHub workflow.

## 2. First-time setup

### Install (once per machine)

```powershell
winget install Microsoft.DotNet.SDK.10
winget install Microsoft.PowerShell          # pwsh 7.4+; hooks need it, also on Windows
winget install Git.Git
winget install Microsoft.Bicep               # bicep lint/build, what-if
winget install OpenJS.NodeJS.LTS             # npx for the Azure MCP server
winget install Anthropic.ClaudeCode          # or: npm install -g @anthropic-ai/claude-code
# Optional: Azure Functions Core Tools (func start) and Azurite for local Functions runs
winget install Microsoft.Azure.FunctionsCoreTools
npm install -g azurite
```

Use Windows Terminal with a **PowerShell 7** profile, or the Claude Code extension in VS Code
(recommended extensions are in `.vscode/extensions.json`).

### Create your repo from the template

Unzip `claude-dotnet-azure-harness.zip`, then:

```powershell
cd claude-dotnet-azure-harness
git init; git add -A; git commit -m "Start from Claude .NET Azure harness"
./init.ps1                    # restore, Pester + PSScriptAnalyzer, build, smoke test, tests
./build.ps1 install-azure     # Az.Accounts, Az.Resources, Az.OperationalInsights, Az.Functions
./build.ps1 check             # should end with "check passed"
```

### Tell the harness what production looks like

Edit `azure-guard.json` before the first Azure session:

| Key | Meaning |
| --- | --- |
| `productionSubscriptionPatterns` | Wildcards on subscription **names** that are production (`*prod*`). |
| `productionSubscriptionIds` | Exact production subscription ids. Safer than names; add yours. |
| `allowedWriteSubscriptionIds` | If non-empty, the **only** subscriptions where writes may even be asked about (your dev/sandbox). Recommended. |
| `productionResourcePatterns` | Wildcards on resource and resource-group names in a command (`*-prod-*`). |
| `workload`, `defaultLocation` | Used by the naming helper and scripts. |

### First Claude session

```powershell
Connect-AzAccount                                  # your corporate sign-in
Set-AzContext -Subscription '<your dev subscription>'
claude
```

On first start Claude Code asks you to trust the folder and to approve the project MCP servers
(`azure`, `microsoft-learn`); approve both. The session-start hook then tells Claude your branch,
progress and Azure context, for example
`Azure (Az PowerShell): you@contoso.com, subscription 'Contoso-Dev' (...), non-production.`
Try `/azure-context` to see the same thing.

## 3. Azure sign-in: how Claude uses your Connect-AzAccount

You sign in; everything else reuses that sign-in:

| Consumer | How it gets your identity |
| --- | --- |
| Claude's PowerShell commands (`Get-Az*`, `Invoke-AzOperationalInsightsQuery`) | Az PowerShell **context autosave** (on by default) shares your `Connect-AzAccount` context with every new `pwsh` process. |
| Hooks and scripts (`tools/AzHarness`) | `Get-AzContext` only. `Assert-HarnessAzureContext` stops with "run Connect-AzAccount" guidance when there is none. |
| Azure MCP server (`.mcp.json`) | `AZURE_TOKEN_CREDENTIALS=AzurePowerShellCredential`: the server asks Az PowerShell for tokens, so it uses the same account. Started with `--read-only`. |
| Azure CLI (`az`) | Separate login, **not** shared. The harness uses Az PowerShell everywhere so you only sign in once. |

What is enforced:

- **No sign-in by Claude.** `Connect-AzAccount`, `Disconnect-AzAccount`, `az login`, `azd auth login`,
  `Get-AzAccessToken`, `az account get-access-token`, `Save/Import/Clear-AzContext` are denied by
  the `Guard-Azure` hook (and by deny rules in `.claude/settings.json`). Claude is told to stop and
  ask you to sign in, which is what you'll see when your token expires:
  *"Please run Connect-AzAccount in your PowerShell window, and tell me when done."*
- **Subscription switches ask you** (`Set-AzContext`, `az account set`).
- **Writes are checked against your current context.** Any Azure-changing command (New/Set/Remove/
  Update/Start/Stop/...-Az*, `az ... create/delete/update`, `azd up`, `func azure functionapp
  publish`, `Invoke-AzRestMethod -Method PUT`, `scripts/Deploy-Infra.ps1`, `terraform apply`) is:
  - **denied** if the context is production, or the command names a production subscription or
    resource, or you're not signed in, or the subscription isn't in `allowedWriteSubscriptionIds`;
  - otherwise **asked**: you get a permission prompt naming the subscription, even in auto mode.
- **Reads and previews pass:** `Get-Az*`, KQL queries, `az ... list/show`, what-if (`-WhatIf`,
  `az deployment ... what-if`, `Invoke-BicepWhatIf.ps1`), including against production.
- **Secrets stay out of context:** `.env`, `local.settings.json`, `*.pfx`, publish profiles and
  `~/.azure` token caches are blocked for reads, edits and shell commands.

Corporate notes: conditional access, MFA and device compliance all happen in your own
`Connect-AzAccount`, so the harness works with them unchanged. If your org uses WAM / broker
sign-in, keep using it; the context is still saved. If your org disables context autosave, run
`Enable-AzContextAutosave -Scope CurrentUser` yourself (Claude can't), or start `claude` from the
same pwsh window you signed in from.

## 4. Daily workflow

### Small, clear change

Ask directly: *"Make `taskapp list` show creation dates. Test first."* Claude edits, the edit hook
formats each file (`dotnet format whitespace`, Invoke-Formatter + PSScriptAnalyzer, `bicep format`
+ lint), and the Stop hook runs `./build.ps1 check` before it reports back; failures go back to
Claude automatically (up to 3 times).

### New Azure Function endpoint

```
/add-function-endpoint GET /api/tasks/{id} - return one task or 404
```

The skill follows `TasksFunctions` + `TasksFunctionsTests`: tests first (called with a
`DefaultHttpContext`, no host, no Azure), thin adapter over Core, `AuthorizationLevel.Function`,
`[LoggerMessage]` logging, Bicep and `local.settings.sample.json` updated if settings change.
This is also feature F-004 in `feature_list.json`, so `/next-feature` can do it for you.

### Infrastructure change

```
Add a Key Vault to infra/main.bicep with RBAC access for the Function App identity.
/bicep-whatif dev
```

Claude edits Bicep (lint runs on every edit), then `/bicep-whatif` builds, lints, runs
`./scripts/Invoke-BicepWhatIf.ps1` with your context, saves `artifacts/whatif-dev.txt`, and
summarises creates/modifies/deletes with data-loss risk. Ask the `infra-reviewer` agent for a
second look. To deploy to dev, say so; Claude runs `./scripts/Deploy-Infra.ps1 -Environment dev`,
you get a permission prompt (settings + hook), and the script itself shows the what-if and asks
for confirmation again. It refuses prod.

### Production errors

```
/triage-appinsights prod 24
```

Read-only: groups exceptions from Application Insights (`AppExceptions` in the Log Analytics
workspace) via `./scripts/Get-AppInsightsException.ps1`, maps stack frames to files, classifies
causes, and offers a test-first fix. Uses your sign-in; if your account can't read prod logs,
you'll see an RBAC error, not a workaround.

### Bigger or fuzzy feature: spec, plan, build, review

1. `/spec` interviews you and writes `SPEC.md`.
2. `/clear`, then plan mode (Shift+Tab) or *"use the planner agent"* for `plans/<name>.md`.
3. Build from the plan; the Stop hook keeps `check` green.
4. *"Use the reviewer agent"* (and `security-reviewer` / `infra-reviewer` where relevant).

### Model per task

Switch with `/model`: Opus for architecture, tricky debugging, large refactors and reviews; Sonnet
for everyday C#, PowerShell and tests; Haiku for quick scripts and log triage. The agents pin their
own models (section 8).

### Parallel work

`claude -w <name>` starts Claude in a new git worktree; run `./init.ps1` there first. The Azure
context is per user, so parallel sessions share the same subscription: switch it only when no
other session is mid-deploy.

## 5. CI, pull requests and production deploys

- **`ci.yml`**: `./build.ps1 check` on ubuntu and windows (installs Bicep if missing). No Azure.
  Make both `check` jobs required on `main`.
- **`claude-code-review.yml`**: Claude reviews each PR (advisory). Needs `ANTHROPIC_API_KEY`
  (or `CLAUDE_CODE_OAUTH_TOKEN`). **`claude.yml`**: `@claude` in issues and PRs.
- **`infra-deploy.yml`**: manual (`workflow_dispatch`) what-if, then deploy, per GitHub
  environment (`dev`, `test`, `stage`, `prod`) with OIDC federated credentials (no secrets) and
  required reviewers on `prod`. This is the only path to production. Claude never triggers it.
- The PR template asks for the what-if output on infra changes.

## 6. Long-running and unattended work

### The multi-session harness

`feature_list.json` holds small, verifiable features (`passes: false`), `claude-progress.txt` is
the hand-off log. `/plan-features` creates the list from a spec; `/next-feature` does one feature
per session (bearings, `./init.ps1`, test first, verify, `check`, flip `passes`, log, commit).

### Running Claude unattended

`./scripts/Start-UnattendedRun.ps1 -MaxSessions 3` on a branch (refuses `main`). Each session is
`claude -p /next-feature --permission-mode dontAsk` with an explicit `--allowedTools` list: build,
test, format, bicep build/lint, git add/commit. No push, no `dotnet add`, no Azure commands at all,
so unattended runs never touch Azure even if your token is valid. Transcripts go to `.claude-run/`.

Answer these five before you start: what is done (all features pass), what checks prove it
(`check` + Stop hook), what the scope is (this branch, the allow list), what the limits are
(`-MaxSessions`, `-MaxTurns`), and who signs off (you, via PR).

### Scripted review

`./build.ps1 review` runs `scripts/Invoke-ClaudeReview.ps1`: headless, read-only tools only,
reviewer (and infra-reviewer) agents, result in `review.md`.

## 7. The components, one by one

| Path | What it is |
| --- | --- |
| `CLAUDE.md` | Commands, layout, Azure hard rules, conventions, workflow, gotchas. Kept short on purpose. |
| `.claude/rules/*.md` | Loaded only for matching paths: `csharp.md`, `powershell.md`, `tests.md`, `azure.md` (Bicep, naming, identity), `harness-scripts.md`. |
| `.claude/settings.json` | Enables the PowerShell tool; allow/ask/deny permission rules; the hooks. |
| `.claude/hooks/` | `Get-SessionContext` (SessionStart), `Protect-Paths` and `Guard-Azure` (PreToolUse), `Format-OnEdit` (PostToolUse), `Invoke-QualityGate` (Stop), `HookIO.psm1`. All run as `pwsh -NoProfile -NonInteractive -File` (exec form, works on Windows without Git Bash), always exit 0, tested in `tests/powershell/Hooks.Tests.ps1`. |
| `.claude/skills/` | `add-function-endpoint`, `bicep-whatif`, `triage-appinsights`, `azure-context`, `next-feature`, `plan-features`, `spec`, `write-adr`, `release`. |
| `.claude/agents/` | `planner`, `reviewer`, `security-reviewer`, `infra-reviewer` (Opus), `codebase-scout` (Haiku). Reviewers are read-only. |
| `.mcp.json` | `azure`: `npx -y @azure/mcp@3 server start --read-only --mode consolidated` with your Az PowerShell credential. `microsoft-learn`: Microsoft's docs MCP server (HTTP, no auth). |
| `azure-guard.json` | Production patterns and write allow list (section 2). |
| `tools/AzHarness` | `Get-HarnessAzureContext`, `Assert-HarnessAzureContext [-ForWrite]`, `Test-HarnessProductionTarget`, `Get-HarnessResourceName`. Never signs in. |
| `scripts/` | `Invoke-BicepWhatIf.ps1` (read-only), `Deploy-Infra.ps1` (non-prod, confirm), `Get-AppInsightsException.ps1` (read-only), `Start-UnattendedRun.ps1`, `Invoke-ClaudeReview.ps1`, `Models.ps1`. |
| `infra/` | `main.bicep` (Flex Consumption Function App, managed identity, identity-based storage, App Insights + Log Analytics), `main.dev/prod.bicepparam`, `bicepconfig.json` (linter rules as errors). |
| `src/TaskApp.Functions` | Isolated worker with ASP.NET Core integration; `TasksFunctions` (list, add) and `HealthFunction`. |
| `build.ps1` | `install`, `install-azure`, `build`, `test`, `pester`, `lint`, `format`, `check`, `review`, `loop`, `clean`. |

Naming convention (Bicep and `Get-HarnessResourceName`): `<abbr>-<workload>-<env>-<region>[-<nn>]`,
for example `func-taskapp-dev-eus2` or `rg-taskapp-prod-eus2`; storage drops dashes
(`sttaskappdeveus2`, max 24). Tags: `workload`, `environment`, `managedBy`.

## 8. Models and cost

| Where | Model |
| --- | --- |
| Your interactive session | your choice (`/model`): Sonnet for everyday work, Opus for hard problems |
| `planner`, `reviewer`, `security-reviewer`, `infra-reviewer` | `claude-opus-5-5` |
| `codebase-scout` | `claude-haiku-5-5` |
| Unattended loop / scripted review (`scripts/Models.ps1`) | `claude-sonnet-5-5` / `claude-opus-5-5` |
| GitHub workflows | `claude-opus-5-5` (`--model` in the YAML) |

Model IDs live only in `scripts/Models.ps1`, the agents' `model:` lines and the workflows.
Cost levers: Haiku for lookups, `/clear` between tasks, `HARNESS_STOP_GATE=0` for exploration,
`HARNESS_AZURE_CONTEXT=0` to skip loading Az.Accounts at session start.

If you build AI features into your own .NET apps, Claude models are also available in Microsoft
Foundry on Azure, so app code can call them with your Azure identity and billing.

## 9. Adapting the template

1. Replace `src/TaskApp.*`, `tests/TaskApp.Tests`, `tools/TaskOps` and `TaskApp.slnx` with your
   solution; update the commands and layout in `CLAUDE.md`, `$Solution` in `build.ps1`, and the
   smoke check in `init.ps1`.
2. Fill in `azure-guard.json` (production ids, allowed write subscriptions, workload, region).
3. Replace `infra/main.bicep` with your infrastructure; keep the naming suffix and tags, or update
   `Get-HarnessResourceName` to match yours. Add `main.<env>.bicepparam` per environment.
4. If your workspace or resource group names differ from the convention, pass `-WorkspaceId` /
   `-ResourceGroupName` to the scripts, or change the defaults.
5. Adjust the `Protect-Paths.ps1` lists (generated code, migrations) and the secret patterns.
6. Add allow rules for the read-only commands you use daily (`Get-AzSqlDatabase *`, ...); keep
   writes out of `allow`.
7. To let Claude use Azure MCP **write** tools (not recommended), remove `--read-only` and change
   `mcp__azure` from `allow` to `ask` in `.claude/settings.json`.
8. Set up the GitHub environments and federated credentials for `infra-deploy.yml`.

## 10. Troubleshooting

| Symptom | Fix |
| --- | --- |
| Session note says "Not signed in" though you are | Run `Get-AzContext` in a new pwsh window. If it's empty, context autosave is off: run `Enable-AzContextAutosave -Scope CurrentUser` and sign in again. |
| Azure MCP tools fail with auth errors | Same as above; the server uses Az PowerShell. If your org blocks that, remove `AZURE_TOKEN_CREDENTIALS` from `.mcp.json` to use the default chain (it includes Az PowerShell after Visual Studio, VS Code and az). Restart Claude after signing in. |
| `npx` server won't start on Windows | Check `node -v`. If Claude Code can't spawn `npx`, use `"command": "cmd", "args": ["/c", "npx", "-y", "@azure/mcp@3", ...]`. |
| A legitimate command is blocked by Guard-Azure | Read the reason. Production by name is intended. A false positive (for example a commit message that mentions `Connect-AzAccount`): rephrase it, or adjust the regex in `Guard-Azure.ps1` and add a test. |
| Hook JSON errors | A hook printed to stdout. Use `[Console]::Error.WriteLine`, and `$WarningPreference = 'SilentlyContinue'` when loading Az modules. |
| Hooks don't run on Windows | `pwsh` must be on PATH for the user running Claude Code (`where.exe pwsh`). |
| What-if fails "resource group not found" | Create the resource group with `Deploy-Infra.ps1` (dev) or ask your platform team. |
| Stop hook keeps failing | Fix `./build.ps1 check` yourself, or `$env:HARNESS_STOP_GATE = '0'` for the session. |
| `bicep` not found | `winget install Microsoft.Bicep`, then open a new terminal. |

## 11. How this template was checked

On Linux (container) with .NET SDK 10.0.115, PowerShell 7.6, Pester 5.7.1, PSScriptAnalyzer 1.24.0
and Bicep 0.49.2: `./build.ps1 check` passes (format, PSScriptAnalyzer, bicep lint, build with
warnings as errors, 30 xUnit tests, 85 Pester tests including every hook and the Azure guard), and
`./init.ps1` runs end to end. Not verified: Windows itself, a live Azure subscription (what-if,
deploy, App Insights query, Azure MCP sign-in), and Claude Code loading the hooks interactively.
The Azure guard is tested with an injected context, so test `Guard-Azure` on your machine once:
ask Claude to run `Connect-AzAccount` (it must refuse) and to run
`./scripts/Deploy-Infra.ps1 -Environment dev` (you must get a prompt).
