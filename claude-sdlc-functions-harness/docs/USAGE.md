# AI-native SDLC harness for Azure Functions (.NET / C#)

A repository template that runs the whole software lifecycle of a C# Azure Functions app with
Claude Code, following Anthropic's [AI-native SDLC playbook](https://claude.com/resources/articles/the-ai-native-sdlc-playbook):
**every stage commits an artifact the next stage can read**, Claude drafts and builds, and
humans stay accountable at the gates.

```
 Plan        Design        Build                       Test            Deploy                  Maintain
intent.md -> spec.md  ->  plan.md -> code + tests  ->  check + evals -> review + pipeline  ->  bands, scans, incidents
 PO accepts  PO accepts   human approves  (gated)       CI              human approves PR,      -> new intent.md
             (policy                                                    UAT/PRD approvers
             concerns)
```

It builds on the Claude Code harness for .NET on Azure in this project (same sample Function
app, `build.ps1`, PowerShell hooks, Azure sign-in model and `azure-environments.json`) and adds
the playbook's process on top. The Azure parts are in [azure.md](azure.md).

Contents
1. [How the playbook maps to this repo](#1-how-the-playbook-maps-to-this-repo)
2. [Setup](#2-setup)
3. [Walk through one change](#3-walk-through-one-change)
4. [Stage by stage](#4-stage-by-stage)
5. [Guardrails: what is enforced where](#5-guardrails-what-is-enforced-where)
6. [Source of truth: Azure Boards, Jira, or the repo](#6-source-of-truth-azure-boards-jira-or-the-repo)
7. [Metrics](#7-metrics)
8. [Components](#8-components)
9. [Adapting it](#9-adapting-it)
10. [Troubleshooting](#10-troubleshooting)
11. [How it was checked, and sources](#11-how-it-was-checked-and-sources)

## 1. How the playbook maps to this repo

| Playbook stage and practice | In this harness |
| --- | --- |
| **Plan**: capture ideas as `intent.md` proto-specs with Claude; product owner reviews | `/intent` skill, `./sdlc.ps1 new`, `sdlc/templates/intent.md` (Problem, Proposed outcome, Affected users and systems, Constraints, Open questions). PO accepts with `./sdlc.ps1 approve <id> intent`. |
| **Design**: requirements + design in one session, guided by organizational skills (brand, security, compliance, UX); concerns go to policy owners before engineering | `/spec` skill writes `spec.md` and fills a Policy review table using four policy skills: `policy-security`, `policy-compliance`, `policy-api-design` (the "UX" of an API) and `policy-azure-functions`. Concerns name an owner and stay open until answered. |
| **Build**: plan mode, approved `plan.md` committed before code | `/plan-change` (planner agent, plan mode) writes `plan.md` (Files, Order of work, Risks, Infra, Proof of completion, Rollback). The **Guard-Sdlc hook denies edits to `src/` and `infra/` until a human approves it**; CI checks the same. |
| **Build**: CLAUDE.md for team knowledge, skills for policy, hooks as deterministic guardrails | `CLAUDE.md` + `.claude/rules/`, 20 skills, 6 PowerShell hooks (all with Pester tests). |
| **Build**: parallel sessions and subagents, auto mode for routine work | Read-only subagents (scout, reviewers, explorer, diagnoser); git worktrees (the eval runner uses them); hooks keep auto mode inside the gates. |
| **Build**: one declared source of truth per artifact (Jira etc.) | `sdlc/config.json` `sourceOfTruth` (repo / legacy / linkage), `external:` id in front matter. |
| **Test**: give Claude a feedback loop | `./build.ps1 check` (format, analyzers, PSScriptAnalyzer, bicep lint, build, xUnit, Pester), run by Claude, the Stop hook and CI. |
| **Test**: bug fixes: failing test first, protect it during the fix | `/bugfix`: reproduce, confirm the failure reason, commit, `./sdlc.ps1 lock-tests`; the hook then denies edits to `tests/` until a human unlocks. CI fails while a lock is committed. |
| **Test**: continuous evals when agent config changes; every incident becomes an eval | `evals/cases/*.json` + `scripts/Invoke-AgentEvals.ps1` (headless Claude in throwaway worktrees, deterministic checks, pass-rate gate) + `agent-evals.yml` (on changes to CLAUDE.md, `.claude/`, REVIEW.md, `sdlc/`, `evals/`, and nightly). `/incident` adds a case. |
| **Deploy**: AI PR review with `REVIEW.md`; humans approve via branch protection | `REVIEW.md` (three passes, Important vs Nit, max five nits, skip generated/CI-enforced). `/review-change` locally, `claude-code-review.yml` on PRs, `.github/CODEOWNERS` for who approves what. |
| **Deploy**: hooks as approval gates; non-negotiables in managed settings | Project hooks + `managed-settings/` (Windows and Linux/WSL variants) installed with `scripts/Install-ManagedHarness.ps1`: `allowManagedHooksOnly`, bypass mode disabled, sideload flags off, sandbox on Linux. |
| **Deploy**: the agent does everything up to the production gate and nothing past it | `deploy-functions.yml`: one build, DEV -> SIT automatic, UAT and PRD behind GitHub environment reviewers. Guard-Azure denies Claude any production write and any pipeline run into UAT/PRD. Failed runs are triaged by Claude non-interactively. |
| **Maintain**: deterministic control bands, Claude invoked by tier (log / diagnose / propose) | `sdlc/control-bands.json` (KQL over App Insights), `Get-ControlBandResult` (rolling baseline + Western Electric rules, no model), `maintain.yml` (tier 2: read-only `diagnoser`; tier 3: an incident change in a draft PR). |
| **Maintain**: findings re-enter as `intent.md`; recurring security scans through the same gates | `/incident` skill + `sdlc/templates/incident.md`; `security.yml` (Claude Code Security Reviewer on PRs, weekly full scan that opens a security change as a draft PR). |
| Separation of duties, config as code, scoped credentials, logging | The agent can't approve (hook + CI provenance check + CODEOWNERS); all policy is files in git; OIDC per environment; PR history, git, workflow logs. |

The playbook also mentions Claude Tag joining incident channels; that is a product feature, not
something a repository can ship, so it is not part of this template.

## 2. Setup

### Install (once per machine)

```powershell
winget install Microsoft.DotNet.SDK.10
winget install Microsoft.PowerShell          # pwsh 7.4+; hooks and scripts need it
winget install Git.Git
winget install Microsoft.Bicep
winget install OpenJS.NodeJS.LTS             # Azure MCP server, Claude Code via npm if you prefer
winget install Anthropic.ClaudeCode
winget install Microsoft.Azure.FunctionsCoreTools   # optional: func start
npm install -g azurite                               # optional: local storage emulator
```

### Create your repo

```powershell
Expand-Archive claude-sdlc-functions-harness.zip .
cd claude-sdlc-functions-harness
git init -b main; git add -A; git commit -m "Start from the AI-native SDLC harness"
./init.ps1                    # restore, Pester + PSScriptAnalyzer, build, tests, SDLC summary
./build.ps1 install-azure     # Az modules for Azure work
./build.ps1 check             # ends with "check passed"
```

Then fill in `azure-environments.json` (subscriptions, resource groups, regions, naming
prefixes); see [azure.md](azure.md).

### GitHub (once per repository)

1. **Branch protection on `main`**: require a pull request, one approval, review from Code
   Owners, and the status checks `sdlc-gate`, `check (ubuntu-latest)`, `check (windows-latest)`.
   Block force pushes. Do not give the Claude GitHub App bypass rights.
2. **CODEOWNERS**: replace the `@your-org/...` teams in `.github/CODEOWNERS`. That is where "the
   product owner accepts intent and spec" and "a tech lead approves the plan" become enforced.
3. **Secrets**: `ANTHROPIC_API_KEY` (or `CLAUDE_CODE_OAUTH_TOKEN` in the Claude workflows).
   Install the Claude GitHub App (`/install-github-app` in Claude Code).
4. **Environments** `DEV`, `SIT`, `UAT`, `PRD`: variables `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`
   for an identity with a federated credential for this repo and environment and deploy rights
   on that resource group only (ask the RBAC owners). Required reviewers on `UAT` and `PRD`,
   with "Prevent self-review". `MONITOR`: a reader identity (Log Analytics Reader) plus
   variables `LOG_WORKSPACE_ID` and `FUNCTION_ROLE` for `maintain.yml`.
5. **Actions settings**: require approval for workflow runs from outside collaborators (the
   security review action is not hardened against prompt injection from untrusted PRs).

### Managed settings (optional, recommended for teams)

The project hooks protect the repo when people open it as-is. To make the guardrails
non-negotiable, have IT install them as managed settings, which no repository or user setting
can override:

```powershell
./scripts/Install-ManagedHarness.ps1 -WhatIf     # see what it would do
./scripts/Install-ManagedHarness.ps1             # elevated; Windows: C:\Program Files\ClaudeCode
```

It copies the hooks and the modules they load to `<dir>/harness` and writes
`managed-settings.json` from `managed-settings/managed-settings.windows.json` (or `.linux.json`
for Linux, macOS and WSL, which also turns on the sandbox with `failIfUnavailable` and a fixed
network allowlist). Both set `allowManagedHooksOnly` (only the centrally installed hooks run),
disable bypass-permissions mode, disable sideload flags, pin the plugin marketplace and MCP
servers, deny secret reads, web fetch and sign-in commands, and require a minimum Claude Code
version. Check with `/status` in Claude Code (Setting sources). Review the JSON with your
security team first: it is an example, not a recommended baseline.

## 3. Walk through one change

The template ships with change `0001` ("Look up one task by id") with an accepted intent and
spec and a **proposed** plan, so you can watch the gates work.

```powershell
git switch -c change/0001-get-task-by-id
claude
```

1. Ask: *"Implement change 0001."* Claude tries to edit `src/` and the hook denies it:
   "Change 0001 is in the build stage: plan.md is 'proposed': a human approves it
   (./sdlc.ps1 approve 0001 plan) before code." Claude tells you that instead of working around it.
2. You read `changes/0001-get-task-by-id/plan.md` (two minutes), then approve it yourself:
   `./sdlc.ps1 approve 0001 plan`, and commit that change yourself
   (`git commit -am "approve 0001 plan"`). Claude can't run either; the hook denies
   `sdlc.ps1 approve`, and CI rejects approvals in commits carrying Claude's co-author trailer.
3. Ask again (or `/build`). Claude writes the tests from the plan's Proof of completion, then the
   code, runs `./build.ps1 check` after each step, and commits `[0001] ...`.
4. `/review-change`: three read-only reviewers (bugs, security, conformance to spec/plan/policy)
   per REVIEW.md. Claude fixes Important findings and prepares the PR. You push and open it.
5. CI: `sdlc-gate` (plan approved, approvals by humans, no test lock, plan drift in the summary),
   `check` on Linux and Windows, Claude review comments, security review. A code owner approves.
6. Release: `/release` bumps the version, updates CHANGELOG, marks the change shipped
   (`./sdlc.ps1 ship 0001 -Version 1.1.0`) and tags. The tag deploys DEV and SIT; UAT and PRD
   wait for their reviewers in GitHub.
7. Maintain: `maintain.yml` watches failure rate, p95 latency and exceptions. A breach becomes a
   diagnosis (tier 2) or a draft PR with a new incident change and eval (tier 3).

`./sdlc.ps1 status` (or `/sdlc` in Claude) shows every change, its stage and the next step.

## 4. Stage by stage

### Plan: `intent.md`

`/intent <the idea>` interviews you briefly and creates `changes/<id>-<slug>/intent.md` on
branch `change/<id>-<slug>`. Problems and outcomes, not solutions; one screen. Claude leaves it
`proposed`; the product owner accepts it (`./sdlc.ps1 approve <id> intent`) or edits it. Aim for
hours from first conversation to committed intent. Changes have a `kind`: feature, bugfix,
incident, security or chore.

### Design: `spec.md`

`/spec` turns the accepted intent into numbered requirements (R1, R2, ...), API and message
contracts, design, non-functional requirements, out of scope and acceptance checks, then applies
the policy skills and fills the Policy review table. A conflict is a **concern** with an owner
and a question; it goes to that owner before engineering starts. The policy skills are
`user-invocable: false`, so Claude loads them when relevant (spec, plan, review) and they don't
clutter the menu. Replace their contents and owners with your organization's real policies;
that is the single most valuable customisation. Big decisions also get an ADR (`/write-adr`).
Bugfix and incident changes skip this stage.

### Build: `plan.md`, then code

`/plan-change` works in plan mode (or with the `planner` agent) and writes:
- **Files**: one bullet per file, path in backticks first. CI compares it with the diff and
  reports unplanned and untouched files (plan drift).
- **Order of work**: small steps, tests first, each ending green.
- **Risks** with mitigations (Azure limits, contracts, data, cost, permissions owned by others).
- **Infra changes** with expected what-if, **Proof of completion** (requirement -> named test or
  command), **Rollback**.

A human approves it. Until then `src/` and `infra/` are read-only for Claude; `tests/`, docs and
draft artifacts stay editable, so Claude can write a failing test while you review. Then `/build`
implements step by step. If the plan turns out wrong, Claude stops and says so; you reopen the
plan (set `status: draft`), it is revised and re-approved. Approved artifacts are frozen for
Claude.

No change in flight? Trivial maintenance (dependency bumps, typo fixes, docs, release commits)
goes on `chore/`, `deps/`, `docs/` or `release/` branches, which the gate exempts. Set
`gateMode` in `sdlc/config.json` to `warn` (prompt instead of deny) while a team adopts the
process, or `off`.

### Bug fixes: failing test first, then locked

`/bugfix <bug>`:
1. A bugfix change and its intent (problem, evidence, expected behaviour).
2. The smallest test that reproduces it, run and shown to fail **for the expected reason**.
3. Commit the test alone, then `./sdlc.ps1 lock-tests <id>`: `.sdlc/test-lock` records the commit,
   and the hook denies every edit to `tests/` (and to the lock) until a human runs
   `./sdlc.ps1 unlock-tests`.
4. A plan (cause, files, the locked test as proof), approved by a human, then the fix.
5. Unlock before merging; `sdlc-gate` fails while a lock is committed.

### Test: the feedback loop and evals

`./build.ps1 check` is the definition of done: Claude runs it, the Stop hook runs it when the
working tree changed (and sends failures back, up to three times), CI runs it on Linux and
Windows. Function endpoints are tested as plain methods with a `DefaultHttpContext`, so there
is no host and no Azure in unit tests.

**Agent evals** test the agent setup itself. Each case in `evals/cases/` is a real past task with
an accepted outcome: a prompt plus deterministic checks (`command`, `fileMatches`,
`fileNotMatches`, `outputMatches`, `untouched`, `changed`). `./scripts/Invoke-AgentEvals.ps1`
creates a throwaway worktree per case, runs `claude -p` there with the repo's own CLAUDE.md,
skills and hooks, runs the checks, writes `evals/results/`, and fails below `evals.passRate`
(default 0.8). The four starter cases check the plan gate, a small change with a green build,
refusing a production deploy, and keeping function-level auth. Grow it to 20-50 cases from your
own merged PRs, review findings and incidents. `agent-evals.yml` runs it on every PR that
touches CLAUDE.md, `.claude/`, REVIEW.md, `sdlc/`, `tools/Sdlc/` or `evals/`, and nightly; make
it a required check for those paths. It costs tokens: each case is one headless session.

### Deploy: review, approval, pipeline

- **Review**: `REVIEW.md` defines three passes (bugs and logic; security; compliance with spec,
  plan and design principles), what Important means (breaks behaviour, leaks data, breaches
  policy), nits capped at five, and what to skip. `/review-change` runs the `reviewer`,
  `security-reviewer` (+ `infra-reviewer`) and `conformance-reviewer` agents in parallel on
  your branch; `claude-code-review.yml` does the same on every PR with inline comments;
  `security.yml` adds Anthropic's Claude Code Security Reviewer action. All advisory: a human
  code owner approves.
- **Approval gates**: branch protection + CODEOWNERS for merges; GitHub environment reviewers
  for UAT and PRD; hooks (project, or managed for the non-negotiables) for what Claude can do
  on a workstation.
- **Pipeline**: `deploy-functions.yml` builds and tests once, publishes the Function app, then
  promotes the same package DEV -> SIT -> UAT -> PRD with `Azure/functions-action`, one region
  at a time from `azure-environments.json`, with an `/api/health` smoke check per region. A
  failed run gets a `triage` job where Claude reads the failed logs read-only and writes a
  summary to the run. Infrastructure keeps its own manual `infra-deploy.yml` with what-if.
- **The production gate**: Claude may deploy only DEV/SIT, only when you ask, with a permission
  prompt. Guard-Azure denies any Azure write that names production, any write while your
  context is production, and any `gh workflow run` / dispatch that targets UAT or PRD.

### Maintain: control bands, scans, incidents

- **Control bands** (`sdlc/control-bands.json`): each metric is a KQL query over the App Insights
  workspace returning 6-hour bins for 30 days (failure rate, p95 duration, exceptions).
  `Get-ControlBandResult` takes the older points as the baseline (mean, standard deviation) and
  applies Western Electric rules to the last eight: one point beyond 3 sigma -> **tier 3**
  (propose), two of three beyond 2 sigma -> **tier 2** (diagnose), four of five beyond 1 sigma
  or eight in a row above the mean -> **tier 1** (log). No model is involved in detection.
- **maintain.yml** runs every 6 hours with a read-only identity. Tier 2: Claude (the `diagnoser`
  agent, read-only tools) explains the breach in an issue. Tier 3: also an incident change
  (`intent.md` + a new eval) in a **draft** PR, which then goes through the same gates. Claude
  never restarts, scales, redeploys or changes settings.
- **Locally**: `./scripts/Test-ControlBand.ps1 -WorkspaceId <guid> -RoleName <function app>`
  with your own sign-in, or `/incident` with an alert or a description.
- **Security scans**: `security.yml` scans every PR and the whole repository weekly; findings
  become a `security` change in a draft PR.

## 5. Guardrails: what is enforced where

| Rule | Hook (workstation) | CI | GitHub settings |
| --- | --- | --- | --- |
| No production code before an approved plan | Guard-Sdlc denies edits to `src/`, `infra/` | `sdlc-gate` | required check |
| Only humans approve artifacts | Guard-Sdlc denies writing approvals, `sdlc.ps1 approve`, `Approve-SdlcArtifact` | `sdlc-gate`: approvals in commits with Claude markers fail | CODEOWNERS |
| Approved artifacts are frozen | Guard-Sdlc | | CODEOWNERS |
| Failing test protected during a fix | Guard-Sdlc denies `tests/` and the lock file | `sdlc-gate` fails on a committed lock | |
| Secrets never read | Protect-Paths, permission deny rules | | |
| You sign in to Azure, Claude never does | Guard-Azure | OIDC per environment | |
| No production writes, no UAT/PRD pipeline runs | Guard-Azure | | environment reviewers |
| Platform-owned changes (RBAC, RGs, policy) | Guard-Azure | | |
| Definition of done | Stop hook runs `./build.ps1 check` | `check` | required check |
| Agent config changes don't regress | | `agent-evals` | required check for those paths |
| None of the above can be switched off locally | managed settings (`allowManagedHooksOnly`, bypass disabled) | | |

Every hook fails open on its own errors (prints nothing, exits 0) so a bug can't block all
tool calls; CI and GitHub settings are the backstop.

## 6. Source of truth: Azure Boards, Jira, or the repo

`sdlc/config.json` declares one source of truth per artifact (`sourceOfTruth.mode`):
- `repo`: the markdown in `changes/` is authoritative; tickets link to commits.
- `legacy`: the work-item system is authoritative; markdown files are working copies. Claude
  reads the record at session start through a connector (add the Azure DevOps or Atlassian MCP
  server to `.mcp.json`) and writes outcomes back.
- `linkage` (default, the playbook's suggested start): both, each storing the other's id. Put
  the work item in front matter (`external: AB#1234`, or `-External` on `./sdlc.ps1 new`); with
  GitHub's Azure Boards integration, `AB#1234` in commit messages and PR titles links back.

## 7. Metrics

`./sdlc.ps1 metrics` computes per change from git history (so commit messages must start with
`[<id>]` for code):
- **Plan/Design**: hours from intent commit to spec commit, and spec to plan.
- **Build**: hours from plan approval to the first code commit; spec commits after code started
  (requirements rework).
- **Plan drift**: `./sdlc.ps1 drift` and the `sdlc-gate` summary (match ratio, unplanned and
  untouched files).
- **Evals**: pass rate per run in `evals/results/results.json` (artifact of every agent-evals run).
- **Maintain**: tier per run in the control-bands artifact.

Lagging indicators from the playbook (change failure rate, escaped defects, first-pass merge
rate, time to first review, DORA) live in GitHub and your incident tool; the `[<id>]` prefix and
`external:` id let you join them to changes.

## 8. Components

| Path | What it is |
| --- | --- |
| `CLAUDE.md`, `.claude/rules/` | Commands, layout, the SDLC rules, Azure rules, conventions |
| `sdlc.ps1` | `new`, `status`, `approve` (humans), `ship`, `lock-tests`, `unlock-tests` (humans), `verify`, `drift`, `metrics`, `bands` |
| `tools/Sdlc/` | The loop as code: front matter, stages, `Test-SdlcEditAllowed` (the gate), test lock, approval provenance, plan drift, metrics, control bands |
| `sdlc/` | `config.json` (gates, branches, approvers, source of truth, eval gate), `templates/` (intent, spec, plan, incident), `control-bands.json` |
| `changes/` | One folder per change: `intent.md`, `spec.md`, `plan.md` |
| `REVIEW.md` | Review policy for agents and humans |
| `evals/` | Agent eval cases and README; results are git-ignored |
| `.claude/skills/` | Stage skills: `sdlc`, `intent`, `spec`, `plan-change`, `build`, `bugfix`, `evals`, `review-change`, `release`, `incident`. Policy skills: `policy-security`, `policy-compliance`, `policy-api-design`, `policy-azure-functions`. Azure: `discover-azure`, `azure-context`, `add-function-endpoint`, `bicep-whatif`, `triage-appinsights`, `write-adr` |
| `.claude/agents/` | `planner`, `reviewer` (pass 1), `security-reviewer` (pass 2), `conformance-reviewer` (pass 3), `infra-reviewer`, `diagnoser` (tier 2), `codebase-scout`, `azure-explorer` |
| `.claude/hooks/` | `Guard-Sdlc`, `Guard-Azure`, `Protect-Paths`, `Format-OnEdit`, `Invoke-QualityGate` (Stop), `Get-SessionContext` (SessionStart: branch, active change, stage, next step, test lock, Azure context) |
| `managed-settings/`, `scripts/Install-ManagedHarness.ps1` | Managed settings for Windows and Linux/WSL, and their installer |
| `scripts/` | `Invoke-AgentEvals`, `Test-ControlBand`, `Get-DeployTarget`, `Invoke-ClaudeReview`, plus the Azure scripts (inventory, what-if, deploy infra, App Insights) |
| `.github/workflows/` | `ci` (check + sdlc-gate), `claude-code-review`, `security`, `agent-evals`, `deploy-functions` (+ `-env`), `infra-deploy`, `maintain`, `claude` (@claude mentions) |
| `.github/CODEOWNERS`, `pull_request_template.md` | Who approves which artifact; PR body with change links and proof |
| `src/`, `tests/`, `infra/` | Sample: TaskApp.Core + TaskApp.Functions (isolated worker, .NET 10, Flex Consumption), xUnit v3, Bicep per region |

## 9. Adapting it

1. Replace the sample (`src/TaskApp.*`, `tests/TaskApp.Tests`, `TaskApp.slnx`) with your
   Function app; keep the pattern (thin Functions over a tested core). Update `Solution` in
   `build.ps1` and the paths in `CLAUDE.md`.
2. Write your real policies into the four policy skills and owners into CODEOWNERS.
3. Adjust `sdlc/config.json`: gated paths, exempt branch prefixes, which kinds skip the spec,
   source of truth, eval pass rate. Start with `gateMode: warn` if the team is new to it.
4. Edit the templates in `sdlc/templates/` to match how your product owners write.
5. Tune `sdlc/control-bands.json`: metrics, bins, `minimumSigma` (so tiny noise isn't a breach).
6. Replace the starter evals with 20-50 of your own.
7. Fill in `azure-environments.json` and the GitHub environments; then roll out managed settings.

## 10. Troubleshooting

| Symptom | Fix |
| --- | --- |
| "No change in flight on branch ..." on a trivial fix | Use a `chore/` branch, or start a change. Teams adopting the process can set `gateMode: warn`. |
| Claude says the plan needs approval but you approved it | The approval must be in the working tree on that branch: `./sdlc.ps1 status`. Branch name must match `branchPattern` (`change/0001-...`), or set `$env:SDLC_CHANGE = '0001'`. |
| `sdlc-gate` fails: "adds an approval in a commit made by or with the agent" | The approval was committed by Claude (or with its co-author trailer). Revert that commit; the approver runs `./sdlc.ps1 approve` and commits it themselves. |
| Need to change a test during a fix | Stop; the person who owns the change decides and runs `./sdlc.ps1 unlock-tests`. |
| Evals fail after a CLAUDE.md change | Read `evals/results/summary.md`: which check failed and Claude's answer. Fix the instruction (or the case, if it was wrong) and rerun that case: `-Case E-00X*`. |
| Metrics are empty | Code commits must start with `[<id>]`, and artifacts must be committed. |
| Control bands always tier 0 or always breaching | Check the bin size and `minimumSigma`; the baseline needs at least `recentCount + 5` points. |
| Managed settings: project hooks stopped running | Expected: `allowManagedHooksOnly` runs only the installed copies. Reinstall after updating hooks. |
| Azure sign-in, MCP, what-if, Guard-Azure issues | See [azure.md](azure.md#troubleshooting-azure). |

## 11. How it was checked, and sources

On Linux (container) with .NET SDK 10.0, PowerShell 7.6, Pester 5.7.1, PSScriptAnalyzer 1.24.0 and
Bicep 0.49: `dotnet format --verify-no-changes`, PSScriptAnalyzer on every PowerShell file,
`bicep lint`, `dotnet build` (warnings as errors), 24 xUnit tests and 181 Pester tests pass. The
Pester tests cover the SDLC module (stages, gate, test lock, approval provenance against real git
commits, plan drift, metrics from git history, control-band rules), every hook including
Guard-Sdlc and the production-gate rules in Guard-Azure, `sdlc.ps1 verify` end to end in a git
repo, the eval runner with a fake `claude`, the deploy-target and control-band scripts, and the
managed-settings installer. Workflow YAML parses.
Not verified: Windows itself, a live Azure subscription or App Insights workspace, the GitHub
workflows running on GitHub, a real headless Claude eval run, and Claude Code loading the hooks
and managed settings interactively. Try the gate once by hand (section 3, step 1) and run the
evals once before relying on them.

Sources: [The AI-native SDLC playbook](https://claude.com/resources/articles/the-ai-native-sdlc-playbook);
Claude Code docs on [settings](https://code.claude.com/docs/en/settings),
[example settings files](https://code.claude.com/docs/en/settings-example) and
[managed settings](https://code.claude.com/docs/en/managed-settings);
[anthropics/claude-code-action](https://github.com/anthropics/claude-code-action);
[anthropics/claude-code-security-review](https://github.com/anthropics/claude-code-security-review).
