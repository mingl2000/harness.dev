# Using the Copilot Dev Harness for .NET (C# + PowerShell)

This guide explains how the template works, how to use it day to day in VS Code or Visual
Studio, how to script the Copilot CLI, and how to adapt it. It is the .NET sibling of the generic
Copilot dev harness: same structure and workflow, with the commands, conventions, hooks and CI
rewritten for C# and PowerShell. Numbers in square brackets point to the [Sources](#sources).

**Contents**
1. [The idea in one paragraph](#1-the-idea-in-one-paragraph)
2. [First-time setup](#2-first-time-setup)
3. [Daily workflow](#3-daily-workflow)
4. [CI and pull requests](#4-ci-and-pull-requests)
5. [Long-running and unattended work](#5-long-running-and-unattended-work)
6. [The components, one by one](#6-the-components-one-by-one)
7. [Models and cost](#7-models-and-cost)
8. [What changed from the generic Copilot harness](#8-what-changed-from-the-generic-copilot-harness)
9. [Adapting the template](#9-adapting-the-template)
10. [Troubleshooting](#10-troubleshooting)
11. [Sources](#sources)

---

## 1. The idea in one paragraph

Add customization only where Copilot doesn't already do the right thing, because more
instructions cost context and can conflict [2]. The harness has three layers:

- **Tell Copilot what it can't see.** Short repository instructions, path-scoped instructions
  for `*.cs`, PowerShell files and tests, skills for team procedures, and custom agents for
  recurring roles [1][2]. These are guidance, not guarantees [2].
- **Give Copilot one check to run.** `./build.ps1 check`: `dotnet format --verify-no-changes`,
  PSScriptAnalyzer, `dotnet build` (warnings are errors), xUnit v3 tests and Pester tests.
  Copilot runs it as it works, an agentStop hook enforces it before Copilot finishes, and CI runs
  it again on Linux and Windows.
- **Enforce the few rules with no exceptions.** Hooks run at fixed lifecycle events whatever the
  model decides [5][11]. Ours deny edits to EF Core migrations, generated code, lock files and
  build output, block any access to secrets, and format edited C# and PowerShell files.

Most C# style lives where the compiler can enforce it: `.editorconfig`, `AnalysisLevel`,
`EnforceCodeStyleInBuild` and `TreatWarningsAsErrors` in `Directory.Build.props`. A rule the
build enforces beats a rule an instruction asks for. A human still approves every merge.

**Why PowerShell for everything.** A .NET team already has the SDK; PowerShell 7 is the one other
runtime needed, and it runs the same scripts on Windows, Linux, macOS and GitHub's runners. So
`build.ps1` replaces `make`, `init.ps1` replaces `init.sh`, and the hooks are `.ps1` scripts
instead of Python.

**Where each surface reads the configuration.** VS Code's Copilot harness, the Copilot CLI and
Copilot cloud agent read the same `.github/` folders: instructions, agents, skills and hooks
[6][8][19]. Visual Studio reads `.github/copilot-instructions.md`, custom agents from
`.github/agents/` and skills from `.github/skills/` [21][22]. Microsoft doesn't document
repository hooks for Visual Studio, so there CI and code review are your enforcement layer.

## 2. First-time setup

**Prerequisites:** the .NET 10 SDK (`global.json` pins the 10.0.1xx band and rolls forward to
later feature bands), PowerShell 7.4+ (`winget install Microsoft.PowerShell` on Windows), git,
VS Code with the C# Dev Kit and PowerShell extensions or Visual Studio 2026, a Copilot plan that
includes Claude models [18], and optionally the Copilot CLI (`npm install -g @github/copilot`,
then `copilot login`) [12].

```powershell
git clone <this-template> my-project; cd my-project
Remove-Item -Recurse -Force .git; git init; git add -A; git commit -m "Start from Copilot .NET harness"
./init.ps1          # dotnet restore, Pester + PSScriptAnalyzer (.tools/modules), build, smoke test, tests
./build.ps1 check
code .
```

`./build.ps1 install` installs Pester (5.5+) and PSScriptAnalyzer (1.23+) from the PowerShell
Gallery with `Save-PSResource` (ships with PowerShell 7.4) into the gitignored `.tools/modules`
folder. `build.ps1` and the edit hook add that folder to `PSModulePath` for their own process, so
nothing goes into `Documents\PowerShell\Modules`, where Windows Controlled Folder Access or a
OneDrive-redirected Documents folder makes installs fail. On Windows, if script
execution is blocked, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once; don't put
`-ExecutionPolicy Bypass` in committed scripts.

**Trust the workspace** when VS Code asks. Repository hooks need a trusted folder [5], and the
CLI loads workspace MCP servers and repo hooks only once you trust the folder [19].

**Confirm the setup in VS Code** (Command Palette → **Chat: Open Customizations**) [1]:
- *Instructions* lists `copilot-instructions.md`, `csharp.instructions.md`,
  `powershell.instructions.md`, `tests.instructions.md`, `harness-scripts.instructions.md`,
  `code-review.instructions.md`.
- *Agents* lists `planner`, `reviewer`, `security-reviewer` (`codebase-scout` is hidden from the
  picker on purpose: `user-invocable: false`).
- *Skills* lists `spec`, `plan-features`, `next-feature`, `release`, `write-adr`.
- *Hooks* lists the four events from `.github/hooks/harness.json`.

Verify in a fresh chat: creating a file doesn't mean the agent uses it [1][2].

**In the CLI:** `copilot skill list` and `copilot instruction list` show what a session will load;
`/env` inside a session lists loaded hooks [19].

**Recommended user settings.** VS Code applies terminal auto-approve rules from *User* settings,
not workspace settings, for Copilot sessions [7]. Add the check commands so Copilot doesn't stop
to ask for them:

```jsonc
// settings.json (User)
"chat.tools.terminal.autoApprove": {
  "./build.ps1": true,
  "dotnet build": true,
  "dotnet test": true,
  "/^dotnet format\\b/": true,
  "Invoke-Pester": true,
  "git push": false,
  "/^dotnet nuget push\\b/": false
}
```

Leave the permission level at *Manual* (default) until you trust the setup [7].

**Personal preferences** go in your user folder, not the repo: `~/.copilot/copilot-instructions.md`,
`~/.copilot/agents/`, `~/.copilot/skills/` [6][19], and `.github/copilot/settings.local.json`
for CLI repo overrides (gitignored).

## 3. Daily workflow

### Small, clear change
Use a Copilot session with the built-in **Agent**, and be specific: name the file, the symptom
and what "fixed" looks like [12][17]:

```text
`taskapp done 3` throws when tasks.json is empty. Look at TaskStore.cs, write a failing xUnit
test in TaskStoreTests that reproduces it, then fix it
```

Copilot edits; the postToolUse hook runs `dotnet format whitespace` on each edited `.cs` file
and `Invoke-Formatter` + PSScriptAnalyzer on each edited PowerShell file; when Copilot tries to
finish, the agentStop hook runs `./build.ps1 check`, and if anything fails Copilot gets the
output as its next prompt and keeps going. Ask for evidence (commands and output), not just
"tests pass" [2].

### In Visual Studio
Copilot Chat in Visual Studio picks up the repository instructions, the custom agents in the
agent picker and the skills [21][22]. Use the same prompts and agents. Because hooks are not
documented for Visual Studio, ask Copilot to run `./build.ps1 check` before it finishes (the
instructions already tell it to) and rely on CI for enforcement.

### Bigger or fuzzy feature: spec, plan, build, review
1. **Spec.** `/spec` interviews you and writes `SPEC.md`.
2. **Plan.** Switch to the `planner` agent (Opus). It reads the code, asks questions and writes
   `plans/<name>.md`, then stops. In the CLI use `/plan` or Shift+Tab [12].
3. **Build.** Click the planner's **Build this plan** handoff (VS Code only [4]), or start a new
   chat with `implement plans/<name>.md`.
4. **Review with fresh eyes.** Ask *"use the reviewer agent to compare the diff against
   SPEC.md"*. The reviewer has no edit tool and hasn't seen your conversation [2]. For changes
   touching input handling, processes, auth, or scripts that run in CI, also run
   `security-reviewer`, which knows the common C# and PowerShell traps.
5. **Commit and PR.** Copilot can write the commit and open the PR. `git push` stays manual.

### Hand work to the cloud
Assign an issue to Copilot, or run `/delegate` in the CLI, and Copilot cloud agent opens a PR
while you keep working [12][17]. Write the issue like a prompt: problem, acceptance criteria,
where to look [17]; `.github/ISSUE_TEMPLATE/copilot-task.yml` is that form. The cloud agent runs
on Linux and honours only the `bash` field of hooks [11]; ours call `pwsh`, which GitHub's Ubuntu
runners include, and `copilot-setup-steps.yml` installs the .NET SDK from `global.json`.

### Parallel work
Run separate tasks in separate git worktrees and run `./init.ps1` in each new worktree. In the
CLI, `/fleet` runs parallel subagents for one task [12].

## 4. CI and pull requests

| Piece | Trigger | What it does |
| --- | --- | --- |
| `ci.yml` | push to main, every PR | `./build.ps1 check` on `ubuntu-latest` and `windows-latest`, after `dotnet restore --locked-mode`. Uploads Pester results. Make both jobs required checks. |
| Copilot code review (ruleset) | PR opened / updated | Native review guided by `copilot-instructions.md` and `code-review.instructions.md` [9][15]. |
| `copilot-setup-steps.yml` | used by Copilot cloud agent | `setup-dotnet` from `global.json`, then `./init.ps1` [16]. |
| `copilot-cli-review.yml` | `copilot-review` label, or manual | Optional: runs `scripts/Invoke-CopilotReview.ps1` (the `reviewer` agent on Opus 5.5) and posts the result as a PR comment [14]. |
| `dependabot.yml` | weekly | NuGet updates (into `Directory.Packages.props`) and action updates, reviewed like any PR. |

**Turn on Copilot code review** [15]: *Settings → Rules → Rulesets → New branch ruleset*, target
the default branch, enable **Automatically request Copilot code review**. Leave *Allow Copilot
approvals to count toward merge requirements* off; require CI and one human approval.

**Cloud agent environment** [16]: `copilot-setup-steps.yml` must be on the default branch, with a
single job named `copilot-setup-steps` (max 59 minutes). Run it once from the Actions tab.

**Copilot CLI in Actions** [14]: needs `copilot-requests: write`; the built-in `GITHUB_TOKEN`
works for organization-owned repos when the org allows it, and personal repos need a
fine-grained PAT with **Copilot Requests** stored as `COPILOT_GITHUB_TOKEN`.

## 5. Long-running and unattended work

### The multi-session harness
For work bigger than one session, the template uses the feature-list pattern from Anthropic's
"Effective harnesses for long-running agents" [20]:

| File | Role |
| --- | --- |
| `feature_list.json` | Ordered small features, each with verification `steps` and `"passes": false`. Sessions may only flip `passes`. |
| `copilot-progress.txt` | Append-only log of what each session did and how it verified it. |
| `init.ps1` | Brings any checkout to a built, tested state with a smoke run of the CLI. |
| git history | Each session ends with a descriptive commit. |

Flow: `/spec` → `/plan-features` (runs only when you type it) → `/next-feature` once per fresh
session. The sessionStart hook puts the branch, recent commits, the last progress entries and the
open feature count into context. The sample list has two C# features and one PowerShell feature.

### Running Copilot unattended (CLI)
`./scripts/Start-UnattendedRun.ps1 -MaxSessions 5` (or `./build.ps1 loop`) runs `copilot -p` once
per feature in fresh sessions, and refuses to run on `main`. Answer five questions first:

1. **Done?** All features in `feature_list.json` pass.
2. **Can it check its own work?** `./build.ps1 check`, the agentStop hook (`--trust-folder` loads
   repo hooks for the session [13][19]), and each feature's `steps`.
3. **What can it touch?** File edits; `./init.ps1`, `./build.ps1`; `dotnet build/test/format/run/restore`;
   `Invoke-Pester`; `git add/commit/log/diff/status`. Denied: `git push`, `dotnet nuget`,
   `dotnet add` (no new packages unattended), `Remove-Item`, `rm`, writes to `.env`. The CLI
   matches `dotnet` with its subcommand, so `shell(dotnet test)` doesn't allow `dotnet nuget push`
   [19]. Deny rules win over every allow. No `--allow-all`/`--yolo` [12].
4. **What stops it?** `--max-ai-credits` per session and `-MaxSessions` [19].
5. **Who signs off?** You: read `copilot-progress.txt`, `git log`, the transcripts and usage in
   `.copilot-run/`, then open a PR, which gets CI and Copilot code review.

Try one session first (`-MaxSessions 1`), read the transcript, then let it run longer.

### Scripted review
`./build.ps1 review` runs `scripts/Invoke-CopilotReview.ps1`: the `reviewer` agent on Opus 5.5,
read-only git only, writes denied, output in `review.md`. The CI workflow uses the same script.

## 6. The components, one by one

### .NET build configuration
| File | Purpose |
| --- | --- |
| `global.json` | Pins the SDK band and opts `dotnet test` into Microsoft.Testing.Platform, required by xUnit v3 on the .NET 10 SDK. |
| `Directory.Build.props` | net10.0, nullable, `TreatWarningsAsErrors`, `AnalysisLevel=latest-recommended`, `EnforceCodeStyleInBuild`, lock files. |
| `Directory.Packages.props` | Central package versions. Projects reference packages without versions. |
| `.editorconfig` | Formatting, naming (`_camelCase` private fields), analyzer severities; test-only relaxations under `[tests/**.cs]`. |
| `TaskApp.slnx` | The solution, in the XML format that is the .NET 10 default. |
| `PSScriptAnalyzerSettings.psd1` | One rule set for `./build.ps1 lint`, the postToolUse hook and the VS Code PowerShell extension. |

### `build.ps1` tasks
`install`, `build`, `test` (`-Filter '*Name*'` for one test), `pester`, `lint`, `format`,
`check`, `review`, `loop`, `clean`. Every native command's exit code is checked, so `check`
stops at the first failure with a clear message.

### Repository instructions (`.github/copilot-instructions.md`)
Applied to every request by VS Code, Visual Studio, the CLI, cloud agent and code review [8][9][21].
Ours holds only commands (including one test and one Pester file), the layout, a few
conventions, workflow decisions and gotchas. Leave what the analyzers enforce to them [2].

### Path-specific instructions (`.github/instructions/*.instructions.md`)
| File | `applyTo` | Covers |
| --- | --- | --- |
| `csharp.instructions.md` | `**/*.cs` | Nullability without `!`, async and CancellationToken, TimeProvider, argument guards, no silent suppressions. |
| `powershell.instructions.md` | `**/*.ps1,**/*.psm1,**/*.psd1` | 7.4+, StrictMode, approved verbs, no aliases, ShouldProcess, cross-platform paths, `$LASTEXITCODE`, no Invoke-Expression. |
| `tests.instructions.md` | `tests/**` | xUnit v3 with TempDb, in-process CLI tests, Pester 5 with `$TestDrive`. |
| `harness-scripts.instructions.md` | hooks, scripts, workflows, build.ps1, init.ps1 | Hook I/O contract and safe CLI flags. |
| `code-review.instructions.md` | `**`, `excludeAgent: "cloud-agent"` | Review focus for C#, PowerShell and the harness [9]. |

### Skills (`.github/skills/<name>/SKILL.md`)
Same five as the generic harness, with .NET commands: `/spec`, `/plan-features`,
`/next-feature`, `/release` (bumps `<Version>` in the csproj files and `ModuleVersion` in the
module manifest), `/write-adr`. Skills load progressively and double as slash commands [3][19].
Skills with side effects set `disable-model-invocation: true` [3]. Prompt files
(`.github/prompts`) are not loaded by the Copilot harness or the CLI, so the template has none [1][6].

### Custom agents (`.github/agents/*.agent.md`)
| Agent | Tools | Model | Notes |
| --- | --- | --- | --- |
| `planner` | read, search, web, edit | Opus 5.5 → Sonnet 5.5 | Writes only the plan; **Build this plan** handoff in VS Code. |
| `reviewer` | read, search, execute | Opus 5.5 → Sonnet 5.5 | Read-only git; correctness gaps against the spec. |
| `security-reviewer` | read, search, execute | Opus 5.5 | C# (SQL, Process.Start, BinaryFormatter, TypeNameHandling, cert validation), PowerShell (Invoke-Expression, plain-text secrets, Bypass) and workflow injection. |
| `codebase-scout` | read, search | Haiku 5.5 | Hidden lookup helper. |

Visual Studio lists repository agents in its picker; if an agent omits `model`, it uses the
picker's model, and tool names can differ between Copilot surfaces [22].

### Hooks (`.github/hooks/harness.json` + `scripts/`)
Each hook is `pwsh -NoProfile -NonInteractive -File .github/hooks/scripts/<name>.ps1` in both the
`bash` and `powershell` fields, so it runs the same everywhere. Commands run from the repository
root [19]. `HookIO.psm1` reads the event from stdin, accepts camelCase (`toolName`/`toolArgs`)
and snake_case (`tool_name`/`tool_input`) payloads and `toolArgs` as a JSON string, and writes one
JSON object to stdout [11][19].

| Script | Event | Behaviour |
| --- | --- | --- |
| `Get-SessionContext.ps1` | sessionStart | `additionalContext`: branch, uncommitted files, recent commits, last progress entries, open features. |
| `Protect-Paths.ps1` | preToolUse | Denies edits to `Migrations/`, `*.Designer.cs`, `*.g.cs`, `packages.lock.json`, `bin/`, `obj/`; denies any tool or shell command touching `.env*` (not `.env.example`), `*.pfx`/`*.p12`/`*.snk`, or `appsettings.*local*/*secret*.json`. |
| `Format-OnEdit.ps1` | postToolUse | `dotnet format whitespace --folder --include` on edited `.cs` files (about 1.5 s, no project load); `Invoke-Formatter` + `Invoke-ScriptAnalyzer` on edited PowerShell files; leftovers go back as `additionalContext`. |
| `Invoke-QualityGate.ps1` | agentStop | If the tree has changes, runs `./build.ps1 check`; on failure returns `decision: "block"` with the last 60 lines (colour codes stripped) [11]. Gives up after 3 blocks (`HARNESS_STOP_GATE_MAX`); `HARNESS_STOP_GATE=0` disables it. |

Rules learned building it:
- A preToolUse hook that crashes **denies** the call [11][19], so every script catches its errors,
  answers `{}` and exits 0.
- Under `pwsh -File`, `Write-Warning`, `Write-Host` and `Write-Information` go to **stdout**
  and would corrupt the JSON. Hooks write diagnostics with `[Console]::Error.WriteLine`. A test
  covers this.
- Each hook starts `pwsh` (about 0.6 s for preToolUse in testing). The quality gate timeout is
  900 s because a cold `dotnet build` plus tests can be slow on a large solution.

`tests/powershell/Hooks.Tests.ps1` runs each hook in a child `pwsh` with real JSON on stdin, so
a broken hook fails CI rather than a session.

### Permissions
No committed allow-list file exists for Copilot. Approvals are your VS Code User settings [7],
CLI prompts saved in `~/.copilot/permissions-config.json`, and `--allow-tool`/`--deny-tool` in
scripts [13][19]. The preToolUse hook is the committed rule everyone gets.

### MCP (`.mcp.json`)
Workspace MCP servers in the `mcpServers` format, read by the Copilot harness and the CLI [6][19].
It starts empty. Add a server only for a tool Copilot can't reach from the shell (for example a
NuGet or internal docs server).

### `scripts/` and `.github/copilot/settings.json`
- `Models.ps1`: model IDs for scripts (override with `HARNESS_MODEL` etc.).
- `Invoke-CopilotReview.ps1`, `Start-UnattendedRun.ps1`: sections 4 and 5.
- `.github/copilot/settings.json`: repo default model for the CLI (`claude-sonnet-5.5`) [19].

## 7. Models and cost

Same as the generic harness: Sonnet 5.5 for everyday work, Opus 5.5 for the planner and
reviewers, Haiku 5.5 for lookups; runtime IDs `claude-sonnet-5.5`, `claude-opus-5.5`,
`claude-haiku-5.5` [18][19]. Cap scripted runs with `--max-ai-credits` and read
`.copilot-run/usage-*.json`. Copilot code review takes an effort setting, not a model [15].

## 8. What changed from the generic Copilot harness

| Generic harness (Python) | .NET harness |
| --- | --- |
| `Makefile` | `build.ps1` (runs on Windows without make) |
| `init.sh` | `init.ps1` |
| ruff, mypy, pytest | dotnet format + analyzers (warnings as errors), xUnit v3; PSScriptAnalyzer, Pester |
| Python hook scripts + `hookio.py` | PowerShell hook scripts + `HookIO.psm1` |
| `tests/test_hooks.py` | `tests/powershell/Hooks.Tests.ps1` |
| protected `migrations/*`, `*.lock` | protected EF Core `Migrations/`, `*.Designer.cs`, `*.g.cs`, `packages.lock.json`, `bin/`, `obj/` |
| `.env` secrets | `.env`, certificates and keys, local/secret appsettings |
| `tests.instructions.md` | + `csharp.instructions.md`, `powershell.instructions.md` |
| `models.sh`, `copilot_review.sh`, `run_unattended.sh` | `Models.ps1`, `Invoke-CopilotReview.ps1`, `Start-UnattendedRun.ps1` |
| CI on Python 3.10 / 3.13 | CI on Ubuntu and Windows |
| | `dependabot.yml`, `Directory.Packages.props`, `global.json`, `.editorconfig` |

Agents, skills, the feature list workflow, code review setup and MCP are unchanged in shape.

## 9. Adapting the template

1. **Replace the sample app.** Remove `src/TaskApp.*`, `tests/TaskApp.Tests`, `tools/TaskOps`
   and `tests/powershell/TaskOps.Tests.ps1`; add your projects with `dotnet sln add`. Keep
   `Hooks.Tests.ps1`. Update `$Solution` in `build.ps1` and the Layout section of the instructions.
2. **ASP.NET Core / EF Core.** Add the API project, keep `Migrations/` protected, add
   `appsettings.Development.json` patterns to `Protect-Paths.ps1` if they hold secrets, and use
   `dotnet user-secrets`. Integration tests with `WebApplicationFactory` fit the same `dotnet test`.
3. **Windows PowerShell 5.1 scripts.** Add `'5.1'` to `PSUseCompatibleSyntax` targets and note it
   in the script header; the hooks and build script stay on 7.4+.
4. **Commands must agree** in: `build.ps1`, the Commands section of `copilot-instructions.md`,
   `init.ps1`, `ci.yml`, `copilot-setup-steps.yml`, and the allow list in `Start-UnattendedRun.ps1`.
5. **Protected paths.** Edit `$Protected` / `$Secret` in `Protect-Paths.ps1` and their test cases.
6. **Instructions.** Add a line only after you've corrected Copilot about the same thing twice [2].
   Prefer an analyzer or `.editorconfig` rule when one exists.
7. **Share across repos.** Bundle skills, agents and hooks as an agent plugin [1], or put
   org-wide agents in the organization's `.github` repository [8].

## 10. Troubleshooting

| Symptom | Fix |
| --- | --- |
| Hooks don't run, or every tool call is denied | `pwsh` must be on PATH for the process running Copilot (also on Windows). Run a hook by hand: `'{"toolName":"edit","toolArgs":{"path":"x.cs"}}' \| pwsh -NoProfile -File .github/hooks/scripts/Protect-Paths.ps1` should print `{}`. Trust the folder [5][19]. |
| `dotnet test` says VSTest is no longer supported | Keep the `test.runner` entry in `global.json` (Microsoft.Testing.Platform) [23]. |
| `./build.ps1 lint` says PSScriptAnalyzer is missing | `./build.ps1 install`; behind a proxy, allow `www.powershellgallery.com`. |
| `Install-PSResource`: Could not find file `...\Documents\PowerShell\Modules\...` | Controlled Folder Access is blocking `pwsh` from writing to Documents. `./build.ps1 install` avoids that folder; pull the latest `build.ps1`. |
| Running `Invoke-Pester` by hand loads Pester 3.4 | Use `./build.ps1 pester`, or first run `$env:PSModulePath = (Resolve-Path .tools/modules).Path + [IO.Path]::PathSeparator + $env:PSModulePath`. |
| Build fails on an IDE or CA rule Copilot keeps hitting | Fix the code, or change the severity in `.editorconfig` with a comment. Don't turn off warnings-as-errors. |
| Restore fails in CI with a lock file error | Run `dotnet restore` locally and commit the updated `packages.lock.json`. |
| Scripts blocked on Windows | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`. |
| `copilot -p` denies every tool | Add `--allow-tool` rules; non-interactive runs deny anything not pre-approved [14][19]. |
| agentStop keeps blocking on something unrelated | Fix the failing check, or set `HARNESS_STOP_GATE=0` for an exploratory session. |
| A skill never auto-triggers | Sharpen its `description`; run it as a slash command to check [3]. |

## How this template was checked

Built and run on Linux with the .NET 10.0.115 SDK and PowerShell 7.6.11:
- `dotnet build` with warnings as errors: 0 warnings. `dotnet format --verify-no-changes`: clean.
- 23 xUnit v3 tests pass; `./build.ps1 test -Filter` selects single tests.
- 31 Pester tests pass: 6 for TaskOps and 25 for the hooks, which run every hook in a child
  `pwsh` with JSON on stdin, including a real `dotnet format` run and a quality gate block/pass/give-up cycle.
- The quality gate was also run end to end against a deliberately broken C# change: it blocked
  with the failing test output.
- Copilot CLI 1.0.124 discovers the five skills and all six instruction files, and accepts every
  flag both scripts pass (they reach the sign-in step).

Not verified here: **PSScriptAnalyzer** (the PowerShell Gallery wasn't reachable from the build
machine, so `lint`/`format`'s PowerShell half and the full `./build.ps1 check` never ran end to
end), **Windows** (CI covers it on first push), a signed-in Copilot session in VS Code or Visual
Studio, and the cloud agent. Run `./init.ps1` and `./build.ps1 check` once, then one
`/next-feature` session, to confirm on your machine.

## Sources

Retrieved December 2026. Copilot changes quickly; re-check these when something behaves differently.

**Microsoft (VS Code, Visual Studio, .NET)**
1. Customize agents for your workflow: https://code.visualstudio.com/docs/agent-customization/overview
2. Configure AI for your codebase: https://code.visualstudio.com/docs/agents/guides/customize-copilot-guide
3. Use Agent Skills in VS Code: https://code.visualstudio.com/docs/agent-customization/agent-skills
4. Custom agent file reference: https://code.visualstudio.com/docs/agents/reference/custom-agent-file-reference
5. Configure agent hooks in VS Code: https://code.visualstudio.com/docs/agent-customization/hooks
6. Choose an agent harness: https://code.visualstudio.com/docs/agents/run/agent-harnesses
7. Manage approvals and permissions: https://code.visualstudio.com/docs/agents/run/approvals
21. Agent Skills in Visual Studio (Visual Studio blog, May 2026): https://devblogs.microsoft.com/visualstudio/agent-skills-in-visual-studio/
22. Visual Studio March update, build your own custom agents: https://devblogs.microsoft.com/visualstudio/visual-studio-march-update-build-your-own-custom-agents/
23. Testing with `dotnet test` and Microsoft.Testing.Platform: https://aka.ms/dotnet-test-mtp-error

**GitHub**

8. Copilot customization cheat sheet: https://docs.github.com/en/copilot/reference/customization-cheat-sheet
9. Adding repository custom instructions: https://docs.github.com/en/copilot/how-tos/configure-custom-instructions/add-repository-instructions
10. Custom agents configuration: https://docs.github.com/en/copilot/reference/custom-agents-configuration
11. Hooks reference: https://docs.github.com/en/copilot/reference/hooks-reference
12. Copilot CLI best practices: https://docs.github.com/en/copilot/how-tos/copilot-cli/cli-best-practices
13. Copilot CLI programmatic reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference
14. Using Copilot CLI in GitHub Actions: https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli-in-actions
15. Configuring automatic code review by Copilot: https://docs.github.com/en/copilot/how-tos/copilot-on-github/set-up-copilot/configure-automatic-review
16. Customizing Copilot cloud agent's development environment: https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/customize-the-agent-environment
17. Getting the best results from Copilot cloud agent: https://docs.github.com/en/copilot/tutorials/cloud-agent/get-the-best-results
18. Supported AI models in Copilot: https://docs.github.com/en/copilot/reference/ai-models/supported-models
19. Copilot CLI built-in help, version 1.0.124: `copilot help hooks`, `permissions`, `config`, and `copilot --help`

**Other**

20. Effective harnesses for long-running agents (Anthropic Engineering): https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
