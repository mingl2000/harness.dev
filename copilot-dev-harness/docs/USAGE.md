# Using the Copilot Dev Harness

This guide explains how the template works, how to use it day to day in VS Code, how to script
the Copilot CLI, and how to adapt it. Each practice comes from GitHub's or Microsoft's published
Copilot documentation. Numbers in square brackets point to the [Sources](#sources) at the end.

**Contents**
1. [The idea in one paragraph](#1-the-idea-in-one-paragraph)
2. [First-time setup](#2-first-time-setup)
3. [Starting a brand-new project](#3-starting-a-brand-new-project)
4. [Daily workflow in VS Code](#4-daily-workflow-in-vs-code)
5. [CI and pull requests](#5-ci-and-pull-requests)
6. [Long-running and unattended work](#6-long-running-and-unattended-work)
7. [The components, one by one](#7-the-components-one-by-one)
8. [Models and cost](#8-models-and-cost)
9. [Mapping from the Claude Code harness](#9-mapping-from-the-claude-code-harness)
10. [Adapting the template](#10-adapting-the-template)
11. [Troubleshooting](#11-troubleshooting)
12. [Sources](#sources)

---

## 1. The idea in one paragraph

Microsoft's guidance is to start from a recurring problem and add customization only where the
agent doesn't already do the right thing, because more instructions cost context and can
conflict [2]. So the harness has three layers:

- **Tell Copilot what it can't see.** Short repository instructions, path-scoped instructions,
  skills for team procedures, and custom agents for recurring roles [1][2]. These are guidance:
  instructions steer the model but don't guarantee compliance [2].
- **Give Copilot a check to run.** `.\make.ps1 check` (ruff, mypy, pytest). Copilot runs it as it works,
  an agentStop hook enforces it before Copilot finishes, and CI runs it again on every PR.
- **Enforce the few rules with no exceptions.** Hooks run at fixed lifecycle events, whatever the
  model decides [1][5]. Ours deny edits to protected paths and any access to `.env`, and format
  edited files. Keep this set small.

A human still approves every merge.

**One configuration, three surfaces.** VS Code's **Copilot harness** (the default for new agent
sessions since November 2026) runs on the same runtime as the Copilot CLI [6]. It reads
customizations from `.github/agents`, `.github/instructions`, `.github/skills`, `.github/hooks`
and `.mcp.json` [6], which are the same places the CLI [19] and Copilot cloud agent [8] read.
VS Code's older Local harness is deprecated and will be removed in February 2027 [6], so this
template targets the Copilot harness only.

## 2. First-time setup

**Prerequisites:** Windows with PowerShell (7+ recommended; 5.1 works), Python 3.10+ on PATH
as `python`, git, VS Code with GitHub Copilot, a Copilot plan that includes
Claude models [18], and optionally the Copilot CLI (`npm install -g @github/copilot`, then
`copilot login`) [12].

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned   # once per machine, if scripts are blocked
git clone <this-template> my-project; cd my-project
Remove-Item -Recurse -Force .git; git init; git add -A; git commit -m "Start from Copilot dev harness"
.\make.ps1 install
.\make.ps1 check
code .
```

Using a virtual environment? Activate it first (`.venv\Scripts\Activate.ps1`, or select it as
the interpreter in VS Code) so `python` and `taskapp` resolve to it in your terminal, in Copilot's
terminal and in the hooks. To point the scripts at an interpreter without activating, set
`$env:PY = '.venv\Scripts\python.exe'`.

**Trust the workspace** when VS Code asks. Repository hooks need a trusted folder [5], and the
CLI loads workspace MCP servers and repo hooks only once you trust the folder [19].

**Confirm the setup in VS Code** (Command Palette → **Chat: Open Customizations**) [1]:
- *Instructions* lists `copilot-instructions.md`, `tests.instructions.md`,
  `harness-scripts.instructions.md`, `code-review.instructions.md`.
- *Agents* lists `planner`, `reviewer`, `security-reviewer` (`codebase-scout` is hidden from the
  picker on purpose: `user-invocable: false`).
- *Skills* lists `spec`, `plan-features`, `next-feature`, `release`, `write-adr`.
- *Hooks* lists the four events from `.github/hooks/harness.json`.
- Open the **Migrations** view there if you are coming from older customizations [6].

Verify in a fresh chat: creating a file doesn't mean the agent uses it [1][2].

**In the CLI:** `copilot skill list` and `copilot instruction list` show what a session will load;
`/env` inside a session lists loaded hooks [19].

**Recommended user settings.** VS Code applies terminal auto-approve rules from *User* settings,
not workspace settings, for Copilot sessions [7]. Add the check commands so Copilot doesn't stop
to ask for them:

```jsonc
// settings.json (User)
"chat.tools.terminal.autoApprove": {
  "/^\\.[\\\\/]make\\.ps1 (check|test|lint|typecheck)$/": true,
  "/^\\.[\\\\/]init\\.ps1$/": true,
  "/^python -m pytest\\b/": true,
  "git push": false
}
```

Leave the permission level at *Manual* (default) until you trust the setup; *Assisted* lets a
model decide which actions need your review [7].

**Personal preferences** go in your user folder, not the repo: `~/.copilot/copilot-instructions.md`,
`~/.copilot/agents/`, `~/.copilot/skills/` [6][19], and `.github/copilot/settings.local.json`
for CLI repo overrides (gitignored).

## 3. Starting a brand-new project

Use this when the template is the starting point for a new product rather than an existing
codebase. Each phase writes a file that the next phase reads, and each phase starts in a new
chat (VS Code) or after `/clear` (CLI), so Copilot works from what was written down, not from a
long conversation [12]:

| Phase | Tool | Output |
| --- | --- | --- |
| 1. Requirements | `/spec` skill | `SPEC.md` (or `specs/<area>.md`) |
| 2. Technology choices | `planner` agent or `/plan`, then `/write-adr` | `docs/adr/0002-...` onward |
| 3. Architecture preferences | instructions, path-specific instructions, hooks and checks | conventions, each where it is enforced |
| 4. Plan | `/plan-features <spec>`, per spec and after each spec change | `feature_list.json`, updated `init.ps1` |
| 5. Build | `/next-feature` | one verified, committed feature per session [20] |

Requirements come before technology, because the choice of stack depends on them: scale, where
it runs, budget, the team's skills.

### Step 0: copy the template

```powershell
Copy-Item -Recurse copilot-dev-harness my-project; cd my-project
Remove-Item -Recurse -Force .git, .venv, .mypy_cache, .pytest_cache, .ruff_cache, *.egg-info -ErrorAction SilentlyContinue
git init; git add -A; git commit -m "Start from Copilot dev harness"
code .   # trust the workspace so repo hooks load
```

Keep the sample app (`src/taskapp`) until your stack is chosen, so `.\make.ps1 check` and the
agentStop hook keep working in the meantime.

### Step 1: requirements with `/spec`

```text
/spec An expense tracker for a 5-person team: log expenses with receipts, monthly report per
person, export CSV. Web UI, hosted on our Azure subscription.
```

Copilot interviews you in small batches until it can write the spec without guessing, then
writes `SPEC.md`: Goal, Non-goals, Behaviour (numbered requirements), Edge cases, Acceptance
checks, Open questions.

- **`/spec` is optional.** It helps when you start from a rough idea. If the requirements
  already exist (a document, an issue, notes), write `SPEC.md` directly with the same sections,
  or paste them and ask *"turn this into SPEC.md using the spec skill's sections and list what's
  missing under Open questions"*. Later steps only read the file.
- **Constraints.** Answer the non-functional questions during the interview, or add a
  *Constraints* section to `.github/skills/spec/SKILL.md`: scale, latency, security and
  compliance, hosting, budget, team skills, deadline. These drive most technology choices.
- **Acceptance checks** must be commands or observable results, not "works well". They become
  the `steps` in `feature_list.json` later.
- **Larger products:** one file per area, `specs/<area>.md`.

### Step 2: technology choices, one ADR per decision

Decide in roughly this order: language and runtime, framework, data store, hosting and
deployment, auth, then anything else that is expensive to reverse. Let Copilot research and
propose before it writes anything: use the `planner` agent in VS Code, or `/plan` in the CLI [12]:

```text
Read SPEC.md, especially Constraints. Compare three options for the web backend (for example
FastAPI, Django, ASP.NET Core) against those constraints in a table. Recommend one, then use
the write-adr skill with Status: proposed.
```

`/write-adr` follows `docs/adr/0000-template.md`: Context, Decision, Consequences, Alternatives
considered. Review each ADR yourself and set it to `accepted`. The ADRs record why the stack is
what it is, for people and for later Copilot sessions.

**Then make the template match the stack.** These places must agree, or the agentStop hook, CI
and the cloud agent will check the wrong things. Ask Copilot to change them in one task, and to
delete `src/taskapp` and its tests at the same time (keep `tests/test_hooks.py`):

| What | Where |
| --- | --- |
| Commands (install, lint, test, typecheck) | `make.ps1`, Commands in `.github/copilot-instructions.md` |
| What "done" means | `CHECKS` in `.github/hooks/scripts/quality_gate.py` |
| Formatting after each edit | `.github/hooks/scripts/format_on_edit.py` (e.g. `prettier --write`, `dotnet format`) |
| Setup and smoke check | `init.ps1`, plus `pyproject.toml`, `package.json` or `.csproj` |
| CI and cloud agent environment | `.github/workflows/ci.yml`, `.github/workflows/copilot-setup-steps.yml` [16] |
| Commands that run without asking | VS Code *User* setting `chat.tools.terminal.autoApprove` [7]; `--allow-tool` in `scripts/run_unattended.ps1` [13] |

### Step 3: architecture preferences, each where it is enforced

Put each preference at the lightest level that still works. More instructions cost context and
can conflict, and instructions steer the model without guaranteeing compliance [2]:

| How strict | Where | Example |
| --- | --- | --- |
| Why we decided it | `docs/adr/NNNN-*.md` | Layered architecture: the domain has no framework imports, because... |
| Applies to every task | `.github/copilot-instructions.md`, one line pointing at the ADR [9] | `- Layers: api -> services -> domain <- repositories. Domain imports nothing from api/ or db/ (ADR 0004).` |
| Applies to some files | `.github/instructions/<topic>.instructions.md` with `applyTo` [9] | API conventions for `src/api/**`, migration rules for `migrations/**` |
| No exceptions | a hook, or a test or lint rule in `.\make.ps1 check` [5][11] | `PROTECTED` in `protect_paths.py`; an import-layering test |

A path-specific instructions file, in the same form as `tests.instructions.md`:

```markdown
---
applyTo: "src/api/**/*.py"
---
- Endpoints validate input, call one service function, and map errors to HTTP. No DB access here.
- Every endpoint has request/response models; never return ORM objects.
- Raise domain exceptions; src/api/errors.py maps them to HTTP responses (ADR 0005).
```

- **Enforce what matters with a check, not a sentence.** If a rule must never break, make the
  quality gate fail when it does: the agentStop hook sends the failure back and Copilot keeps
  working [11].
- **Add an instruction only after correcting Copilot about the same thing twice** (see
  [Adapting the template](#10-adapting-the-template)).
- **Whole-system overview** goes in `docs/architecture.md`; give the repository instructions a
  one-line pointer to it so Copilot reads it when it needs to, instead of loading it every session.
- **Recurring roles** (for example a "DB schema reviewer") become custom agents in
  `.github/agents/` with restricted tools [2][10].

### Step 4: plan with `/plan-features`

In a new chat, run `/plan-features` for one spec (`/plan-features specs/billing.md`; the default is
`SPEC.md`). The first run turns it into an ordered `feature_list.json`, updates `init.ps1` for
the new stack, logs to `copilot-progress.txt` and commits [20]. Make **F-001 a walking skeleton**: the
smallest end-to-end slice (app starts, one endpoint or screen, database connected, CI green), so
every later feature builds on a baseline that already runs. Review the list before building.

With several specs, run it once per spec. Each feature records the spec it came from
(`"spec": "specs/billing.md"`), so a run only touches that spec's features.

### Step 5: build

Run `/next-feature` once per session, or `.\scripts\run_unattended.ps1` on a branch (see
[Long-running and unattended work](#6-long-running-and-unattended-work)). Before each PR, use
the `reviewer` agent to check the diff against the spec. If an architecture question comes up
mid-build, stop and write an ADR rather than letting a feature decide it.

### Changing the spec later

- **Edit the spec file directly**, or ask *"update SPEC.md: receipts are optional; add an edge
  case for duplicate expenses"*. Don't rerun `/spec` on an existing spec: the skill writes the
  file from scratch and can replace what is there. Use `/spec` again only for a new area
  (`specs/<area>.md`).
- **Then rerun `/plan-features <spec>`.** For that spec only, it appends features for new
  requirements and updates unbuilt features in place. If a feature that is already built
  (`"passes": true`) changed, it appends a "Change F-00N" feature instead of editing it, so
  `passes` never covers behaviour nobody verified. It never deletes: features no longer in the
  spec are listed for you to decide.
- **Build sessions still only flip `passes`.** If Copilot finds a feature is wrong while
  building, it notes it in the progress log; you fix the spec and rerun `/plan-features`.

### What you end up with

```text
SPEC.md                              what and why: requirements, constraints, acceptance checks
docs/adr/0002..NNNN                  how and why: stack and architecture decisions
docs/architecture.md                 optional overview, read on demand
.github/copilot-instructions.md      short: commands, plus one-line pointers to key ADRs
.github/instructions/*.md            conventions for specific folders (applyTo)
.github/hooks, make.ps1              the rules that cannot be broken
feature_list.json                    the plan; each feature with its verification steps
```

## 4. Daily workflow in VS Code

### Small, clear change
Use a Copilot session with the built-in **Agent**, and be specific: name the file, the symptom
and what "fixed" looks like [12][17]:

```text
users report `taskapp done 3` crashes when tasks.json is empty. look at store.py, write a
failing test that reproduces it, then fix it
```

Copilot edits, the postToolUse hook formats each Python file, and when Copilot tries to finish,
the agentStop hook runs `.\make.ps1 check`; if anything fails, Copilot gets the output as its next
prompt and keeps going. Review edits with **Keep** / **Undo** as they land [6]. Ask for evidence
(the commands it ran and their output), not just "tests pass" [2].

### Bigger or fuzzy feature: spec, plan, build, review
1. **Spec.** `/spec` interviews you and writes `SPEC.md`.
2. **Plan.** Switch to the `planner` agent (Opus). It reads the code, asks questions and writes
   `plans/<name>.md`, then stops. In the CLI use `/plan` or Shift+Tab; Copilot saves a plan and
   waits for your approval [12].
3. **Build.** Click the planner's **Build this plan** handoff (VS Code only [4]), or start a new
   chat with `implement plans/<name>.md`. A new chat gives the build a clean context; use
   `/clear` or `/new` between unrelated tasks in the CLI [12].
4. **Review with fresh eyes.** Ask *"use the reviewer agent to
   compare the diff against SPEC.md"*. The reviewer has no edit tool and hasn't seen your
   conversation. Custom agents give a recurring role a consistent scope; restrict tools in the
   agent file, because role text doesn't enforce limits [2]. For risky changes also run
   `security-reviewer`. In the CLI, `/review` and `/security-review` are built in [12][19].
5. **Commit and PR.** Copilot can write the commit and open the PR. `git push` stays manual
   (the user setting above, or `--deny-tool='shell(git push)'` in scripts).

### Hand work to the cloud
For tangential work (docs, a separate module, test coverage), delegate to **Copilot cloud
agent**: assign an issue to Copilot, or run `/delegate` in the CLI, and it opens a PR while you
keep working [12][17]. Write the issue like a prompt: a clear problem, complete acceptance
criteria, and where to look [17]. `.github/ISSUE_TEMPLATE/copilot-task.yml` is that form.
Iterate by mentioning `@copilot` in PR review comments; batch them with *Start a review* [17].

### Parallel work
Run separate tasks in separate git worktrees so edits don't collide, and run `.\init.ps1` in each
new worktree. In the CLI, `/fleet` runs parallel subagents for one task [12].

## 5. CI and pull requests

| Piece | Trigger | What it does |
| --- | --- | --- |
| `ci.yml` | push to main, every PR | `.\make.ps1 check` on `windows-latest`, Python 3.10 and 3.13 (includes the hook self-tests). Make it a required check. |
| Copilot code review (ruleset) | PR opened / updated | Native Copilot review with inline comments, guided by `copilot-instructions.md` and `code-review.instructions.md` [9][15]. |
| `copilot-setup-steps.yml` | used by Copilot cloud agent | Preinstalls dependencies (`init.ps1` under `pwsh` on the Linux runner) so the agent can build and test from step one [16]. |
| `copilot-cli-review.yml` | `copilot-review` label, or manual | Optional: runs `scripts/copilot_review.ps1` (the `reviewer` agent on Claude Opus 5.5) and posts the result as a PR comment [14]. |

**Turn on Copilot code review** [15]: *Settings → Rules → Rulesets → New branch ruleset*, target
the default branch, enable **Automatically request Copilot code review**, and optionally
**Review new pushes** and **Review draft pull requests**. Review depth is set under
*Settings → Copilot → Code review* (Lite / Balanced / Max / Adaptive) [15]. Copilot code review
reads instructions from the PR's head branch [9]; `code-review.instructions.md` uses
`excludeAgent: "cloud-agent"` so only code review uses it [9].

**Copilot can approve PRs if you allow it** [15]. This template's position: leave
*Allow Copilot approvals to count toward merge requirements* **off**, require the `CI` check and
at least one human approval. Copilot's review is advisory.

**Cloud agent environment** [16]: `copilot-setup-steps.yml` must be on the default branch, with a
single job named `copilot-setup-steps`; only `steps`, `permissions`, `runs-on`, `services`,
`snapshot` and `timeout-minutes` (max 59) are honored. Run it once from the Actions tab to check it.

**Copilot CLI in Actions** [14]: the workflow needs `copilot-requests: write` and can authenticate
with the built-in `GITHUB_TOKEN` in organization-owned repositories when the organization allows
Copilot CLI billed to the organization. For a personal repository, store a fine-grained PAT with
the **Copilot Requests** permission as the secret `COPILOT_GITHUB_TOKEN`; the workflow uses it
when present. Non-interactive runs deny anything not pre-approved, so the script passes explicit
`--allow-tool` rules [14][19]. GitHub also points to GitHub Agentic Workflows for automated
use with extra guardrails [14].

## 6. Long-running and unattended work

### The multi-session harness
For work bigger than one session (a whole spec, a migration), the template uses the pattern from
Anthropic's "Effective harnesses for long-running agents" [20], which works the same with Copilot:

| File | Role |
| --- | --- |
| `feature_list.json` | Ordered list of small features, each with verification `steps` and `"passes": false`. Sessions may only flip `passes`. |
| `copilot-progress.txt` | Append-only log: what each session did, how it verified it, notes for the next one. |
| `init.ps1` | Brings any checkout to a runnable state and runs a smoke test. Also used by `copilot-setup-steps.yml`. |
| git history | Each session ends with a descriptive commit, so bad work can be reverted. |

Flow:
1. `/spec` to write `SPEC.md`.
2. `/plan-features [spec]` (the "initializer" session) turns a spec into features in
   `feature_list.json`, checks `init.ps1`, logs and commits. Rerun it for each spec and after a
   spec changes; it only touches that spec's features. It has `disable-model-invocation: true`, so it runs only when you
   type it [3].
3. `/next-feature`, once per fresh session: read progress and git log, pick the top unfinished
   feature, run `init.ps1`, test-first implementation, verify like a user, `.\make.ps1 check`, flip
   `passes`, log, commit. One feature per session. The sessionStart hook already puts the branch,
   recent commits, the last progress entries and the open feature count into context.

The sample `feature_list.json` has three features for the sample app so you can try it now.

### Running Copilot unattended (CLI)
`.\scripts\run_unattended.ps1 [-MaxSessions 5]` (or `.\make.ps1 loop`) runs `copilot -p` once per feature
in fresh sessions on the current branch, and refuses to run on `main`. Before any unattended run,
answer five questions:

1. **What does done look like?** All features in `feature_list.json` pass.
2. **Can it check its own work?** `.\make.ps1 check`, the agentStop hook (the script passes
   `--trust-folder` so repo hooks load for that one session [13][19]), and each feature's `steps`.
3. **What can it touch?** An explicit `--allow-tool` list: file edits, `init.ps1`, `make.ps1`, `python`,
   `taskapp`, `git add/commit/log/diff/status`. `--deny-tool` blocks `git push`, `rm`/`Remove-Item`/`del` and writes
   to `.env`; deny rules win over every allow [13][19]. No `--allow-all`/`--yolo`: GitHub warns
   that automatic approval can allow destructive operations [12].
4. **What stops it?** `--max-ai-credits` per session (a soft cap) [19] and `-MaxSessions` for the
   loop. `--no-ask-user` keeps it from waiting for input [13].
5. **Who signs off?** You: read `copilot-progress.txt`, `git log` and the transcripts in
   `.copilot-run/` (`--share`), check `.copilot-run/usage-*.json` for cost, then open a PR, which
   gets CI and Copilot code review, and a human approves the merge.

Try one session first (`.\scripts\run_unattended.ps1 -MaxSessions 1`), read the transcript, fix the skill or the
prompt, then let it run longer. The CLI also has an interactive **autopilot** mode
(`--autopilot`, capped by `--max-autopilot-continues`) for long tasks you watch less closely [12][19].

### Scripted review
`.\make.ps1 review` runs `scripts/copilot_review.ps1`: the `reviewer` agent on Claude Opus 5.5, read and
read-only git only, writes denied, output in `review.md`. The CI workflow uses the same script.

## 7. The components, one by one

### Repository instructions (`.github/copilot-instructions.md`)
Applied to every request in the repository's context, by VS Code, the CLI, cloud agent and code
review [8][9]. Keep it short and specific: real paths, commands and conventions rather than
generic advice; leave what formatters and linters enforce to those tools [2]. GitHub's own
generator keeps instructions under two pages and not task-specific [9]. Ours holds only commands
(including how to run one test), a few conventions, workflow decisions and gotchas.

You could use `AGENTS.md` instead (also read by all these surfaces [9][19]); pick one so the
two don't drift. `copilot init` / `/init` can draft a first version [19].

### Path-specific instructions (`.github/instructions/*.instructions.md`)
`applyTo` globs scope a file to matching paths [9]; use them for conventions that only apply to
some files, such as tests, instead of growing the main file [2].
- `tests.instructions.md` → `tests/**/*.py`
- `harness-scripts.instructions.md` → hooks, scripts, workflows
- `code-review.instructions.md` → `**`, with `excludeAgent: "cloud-agent"`, so it is review-only [9].
  (The CLI also skips it.)

### Skills (`.github/skills/<name>/SKILL.md`)
A skill packages a multi-step team procedure [1][2]. Copilot reads only each skill's `name` and
`description` until one matches, then loads the body, then any referenced files (progressive
disclosure) [3]. Every skill is also a slash command [3][19]. Skills with side effects
(`release`, `plan-features`) set `disable-model-invocation: true` so they run only when you
type them [3].

| Skill | Purpose |
| --- | --- |
| `/spec` | Interview you, write SPEC.md. |
| `/plan-features` | One spec → `feature_list.json`: creates the list, or adds and updates that spec's features. |
| `/next-feature` | One feature per session, verified and committed. |
| `/release` | Version bump, changelog, tag, push tag. |
| `/write-adr` | Record a decision in `docs/adr/`. |

**Why no prompt files?** VS Code now calls `.github/prompts/*.prompt.md` legacy and Local-harness
only; the Copilot harness and the CLI don't load them. Use skills for new work [1][6][19].

### Custom agents (`.github/agents/*.agent.md`)
A custom agent gives a recurring role focused guidance, tools and a model; you can switch to it
or Copilot can hand it a task when the description fits [1][19]. `tools` uses Copilot's aliases
(`read`, `search`, `edit`, `execute`, `web`, `agent`, `todo`) [10]; `model` accepts one model or
an ordered list to fall back through [4][19].

| Agent | Tools | Model | Notes |
| --- | --- | --- | --- |
| `planner` | read, search, web, edit | Opus 5.5 → Sonnet 5.5 | Writes only the plan file; `handoffs` adds a **Build this plan** button in VS Code (ignored on GitHub.com [10]). |
| `reviewer` | read, search, execute | Opus 5.5 → Sonnet 5.5 | No `edit` tool; told to use read-only git only. Scripted runs also `--deny-tool='write'`. |
| `security-reviewer` | read, search, execute | Opus 5.5 | Exploitable issues only, with severity and fix. |
| `codebase-scout` | read, search | Haiku 5.5 | `user-invocable: false`: Copilot delegates lookups to it; it is not in the picker. |

The same files work as cloud-agent custom agents on GitHub.com [10][17].

### Hooks (`.github/hooks/harness.json` + `scripts/`)
Hooks run your scripts at lifecycle events; the script reads one JSON event on stdin and prints
one JSON object on stdout [5][11][19]. The file format (`"version": 1`, camelCase events,
`bash` + `powershell` commands, `timeoutSec`) is shared by VS Code's Copilot harness, the CLI and
cloud agent [5][6][11]; cloud agent runs only the `bash` command [11]. On Windows the
`powershell` command runs, so it calls `python` (`python3` is usually the Microsoft Store stub);
the `bash` command keeps `python3` for Linux and cloud agent.

| Script | Event | Behaviour |
| --- | --- | --- |
| `session_context.py` | sessionStart | Returns `additionalContext`: branch, uncommitted files, recent commits, last progress entries, open features. |
| `protect_paths.py` | preToolUse | Returns `permissionDecision: "deny"` for edits to `migrations/*`, `src/*/_generated/*`, `*.lock`, and for any read, edit or shell command touching `.env` files (not `.env.example`). |
| `format_on_edit.py` | postToolUse | `ruff format` + `ruff check --fix` on edited Python files; unfixable lint goes back as `additionalContext`. |
| `quality_gate.py` | agentStop | If the tree has changes, runs ruff, mypy and pytest; on failure returns `decision: "block"` with the output as `reason`, which makes Copilot take another turn [11]. Gives up after 3 blocks in a row (`HARNESS_STOP_GATE_MAX`); Copilot itself stops after 8 [11]. `$env:HARNESS_STOP_GATE = '0'` disables it. |

Design notes from the docs:
- A preToolUse hook that crashes **denies** the call; one that times out lets it run [11][19].
  Every script therefore catches its own errors and answers `{}`.
- Tool names differ between clients (Copilot's file tools are `edit`, `create`,
  `str_replace_editor`, `apply_patch` [11]), and payloads come in camelCase
  (`toolName`/`toolArgs`) or Claude style (`tool_name`/`tool_input`) [19]. `hookio.py` accepts
  all of these and filters inside the script rather than relying on a `matcher`.
- Review hook scripts before enabling them; hooks run code [2]. `chat.useHooks: false` in User
  settings turns repository hooks off in VS Code [5].

`tests/test_hooks.py` feeds every hook realistic events, so a broken hook fails CI rather than a session.

### Permissions
There is no committed allow-list file for Copilot the way Claude Code has one. Approvals are:
- **VS Code:** your User-level terminal auto-approve rules and permission level [7] (section 2).
- **CLI interactive:** answer prompts with *"don't ask again in this repo"*; saved in
  `~/.copilot/permissions-config.json` [19].
- **CLI scripted:** `--allow-tool` / `--deny-tool` per run [13][19] (see `scripts/`).
- **Everywhere:** the preToolUse hook, which is committed and enforced for everyone.
- Organization-wide rules belong in Copilot policy and managed settings, which project files
  can't override [19].

### MCP (`.mcp.json`)
Workspace MCP servers, in the `mcpServers` format, read by VS Code's Copilot harness [6] and the
CLI once the folder is trusted [19]. (`.vscode/mcp.json` is the Local-harness format; the CLI
doesn't read it [19].) Cloud agent and code review use the repository's MCP settings on
GitHub.com instead [8]. Start empty; add a server only for a tool Copilot can't reach from the shell.

### `scripts/` and `.github/copilot/settings.json`
- `models.ps1`: model IDs for scripts and workflows (override with env vars).
- `copilot_review.ps1`, `run_unattended.ps1`: see sections 5 and 6.
- `.github/copilot/settings.json`: repo defaults for the CLI; ours sets `"model": "claude-sonnet-5.5"`
  (written by `copilot config --repo model claude-sonnet-5.5`) [19].

## 8. Models and cost

Copilot lists Claude Sonnet 5.5, Opus 5.5 and Haiku 5.5 as generally available [18]. The CLI's
runtime IDs are `claude-sonnet-5.5`, `claude-opus-5.5` and `claude-haiku-5.5` (`copilot help
config` lists them) [19].

- **Everyday work: Sonnet 5.5.** Pick it in VS Code's model picker; the CLI uses it by default in
  this repo. Choosing a model doesn't change the harness: a Claude model in a Copilot session
  still runs on the Copilot harness [6].
- **Planning, review, hard bugs: Opus 5.5.** The `planner`, `reviewer` and `security-reviewer`
  agents switch to it automatically. Raise reasoning with `--reasoning-effort` in the CLI when a
  problem is subtle [19].
- **Lookups: Haiku 5.5** via `codebase-scout`.
- **Cost controls:** `/usage` in the CLI shows limits; `--max-ai-credits` caps a session [19];
  scripted runs write `--usage-output-file`. In Actions with `GITHUB_TOKEN`, usage is billed to
  the organization; use its budgets and dashboards [14]. Model multipliers are on GitHub's
  "Models and pricing" page [18].
- Copilot code review doesn't take a model choice; you set review effort instead [15].
- Use `/clear` or a new chat between unrelated tasks to keep context focused [12].

## 9. Mapping from the Claude Code harness

| Claude Code harness | Copilot harness (this template) |
| --- | --- |
| `CLAUDE.md` | `.github/copilot-instructions.md` |
| `.claude/rules/*.md` (`paths:`) | `.github/instructions/*.instructions.md` (`applyTo:`) |
| `.claude/skills/` | `.github/skills/` (same SKILL.md format) |
| `.claude/agents/*.md` | `.github/agents/*.agent.md` (`tools` aliases, `model` list, `handoffs`) |
| `.claude/settings.json` hooks | `.github/hooks/harness.json` (camelCase events, JSON on stdout) |
| Stop hook, exit 2 | agentStop hook, `{"decision": "block", "reason": ...}` |
| PreToolUse exit 2 | preToolUse `{"permissionDecision": "deny", ...}` |
| `settings.json` permissions | User auto-approve settings (VS Code), `--allow-tool`/`--deny-tool` (CLI), plus the hook |
| `claude -p` loop | `copilot -p` loop with `--trust-folder`, `--max-ai-credits` |
| `claude-code-action` review | Native Copilot code review ruleset (+ optional CLI review workflow) |
| `@claude` in issues | Assign issue to Copilot / `@copilot` in PR comments / `/delegate` |
| `claude-progress.txt` | `copilot-progress.txt` |

The Copilot CLI also reads `.claude/skills`, `.claude/agents`, `CLAUDE.md` and Claude-style hook
names [19], so a repository can carry both setups; keep one source of truth per concept.

## 10. Adapting the template

1. **Replace the sample app.** Delete `src/taskapp` and its tests, add your code, update `pyproject.toml`.
2. **Other languages.** Keep the structure; change the commands in the places that must agree:
   `make.ps1`, `copilot-instructions.md` Commands, `quality_gate.py` CHECKS, `init.ps1`, and
   `copilot-setup-steps.yml`. Add a branch in `format_on_edit.py` (prettier, gofmt, rustfmt).
3. **Protected paths.** Edit `PROTECTED` in `protect_paths.py` and its test cases.
4. **Instructions.** Rewrite them for your project. Add a line only after you've corrected
   Copilot about the same thing twice, and stop when the need is met [2].
5. **Skills and agents.** Check marketplaces for an existing skill or plugin before writing one,
   and review its files before installing [2]. Turn your runbooks into skills.
6. **Share across repos.** Bundle skills, agents, hooks and MCP servers as an agent plugin [1],
   or put org-wide agents in the organization's `.github` repository [8].

## 11. Troubleshooting

| Symptom | Fix |
| --- | --- |
| Hooks or MCP servers don't load | Trust the workspace (VS Code) or folder (CLI) [5][19]. In VS Code check *Chat: Open Customizations → Hooks*; turn on `chat.hooks.showWarnings` [5]. In the CLI, `/env`. |
| A skill never auto-triggers | Sharpen its `description`; verify by running it as a slash command in a fresh chat [3]. |
| `model` in an agent is ignored | Use the runtime ID (`claude-opus-5.5`); `copilot help config` lists them [4][19]. Your plan or org policy may not enable that model [18]. |
| Terminal commands keep asking in VS Code | Put auto-approve rules in User settings, not workspace [7]. |
| `copilot -p` denies every tool | Non-interactive runs deny anything not pre-approved; add `--allow-tool` rules [14][19]. |
| CLI in Actions fails to authenticate | Add `copilot-requests: write`; for personal repos set `COPILOT_GITHUB_TOKEN` [14]. |
| Cloud agent can't build | Run `copilot-setup-steps.yml` from the Actions tab; it must be on the default branch [16]. |
| `make.ps1` / `init.ps1` "cannot be loaded" | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, or `powershell -ExecutionPolicy Bypass -File .\make.ps1 check`. |
| Hooks fail on Windows with "Python was not found" | `python` resolves to the Microsoft Store stub: install Python, or turn off its *App execution alias* in Settings. |
| agentStop keeps blocking on something unrelated | Fix the failing check, or set `$env:HARNESS_STOP_GATE = '0'` for an exploratory session. |
| Prompt files from an older setup do nothing | Convert them to skills (VS Code's Migrations view does this) [6]. |

## How this template was checked

`.\make.ps1 check` passes (ruff, mypy strict on the app and the hook scripts, 40 tests including 23
hook tests). Copilot CLI 1.0.123 discovers the five skills and the repository and path
instructions, and accepts every flag the scripts pass. A signed-in Copilot session was not
available where the template was built, so run one `/next-feature` session yourself to confirm
the hooks fire in your VS Code and CLI.

## Sources

Retrieved December 2026. Copilot changes quickly; re-check these when something behaves differently.
File names like `quality_gate.py` and the sample app are this template's own choices.

**Microsoft (VS Code)**
1. Customize agents for your workflow (overview): https://code.visualstudio.com/docs/agent-customization/overview
2. Configure AI for your codebase (guide): https://code.visualstudio.com/docs/agents/guides/customize-copilot-guide
3. Use Agent Skills in VS Code: https://code.visualstudio.com/docs/agent-customization/agent-skills
4. Custom agent file reference: https://code.visualstudio.com/docs/agents/reference/custom-agent-file-reference
5. Configure agent hooks in VS Code: https://code.visualstudio.com/docs/agent-customization/hooks
6. Copilot harness: Choose an agent harness https://code.visualstudio.com/docs/agents/run/agent-harnesses ;
   Migrate customizations https://code.visualstudio.com/docs/agent-customization/migrate-customizations ;
   "The Copilot harness" (VS Code blog, 2026-11-18) https://code.visualstudio.com/blogs/2026/11/18/copilot-harness ;
   VS Code retires the Local harness in February 2027 (GitHub changelog) https://github.blog/changelog/2026-11-16-vs-code-retires-the-local-harness-in-february-2027
7. Manage approvals and permissions: https://code.visualstudio.com/docs/agents/run/approvals

**GitHub**

8. Copilot customization cheat sheet: https://docs.github.com/en/copilot/reference/customization-cheat-sheet
9. Adding repository custom instructions: https://docs.github.com/en/copilot/how-tos/configure-custom-instructions/add-repository-instructions
10. Custom agents configuration: https://docs.github.com/en/copilot/reference/custom-agents-configuration
11. Hooks reference: https://docs.github.com/en/copilot/reference/hooks-reference
12. Copilot CLI best practices: https://docs.github.com/en/copilot/how-tos/copilot-cli/cli-best-practices
13. Copilot CLI programmatic reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference
14. Using Copilot CLI in GitHub Actions: https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli-in-actions ;
    Automating tasks with Copilot CLI and GitHub Actions https://docs.github.com/en/copilot/how-tos/copilot-cli/automate-copilot-cli/automate-with-actions ;
    Copilot CLI no longer needs a PAT in GitHub Actions (changelog, 2026-07-02) https://github.blog/changelog/2026-07-02-copilot-cli-no-longer-needs-a-personal-access-token-in-github-actions/
15. Configuring automatic code review by Copilot: https://docs.github.com/en/copilot/how-tos/copilot-on-github/set-up-copilot/configure-automatic-review
16. Customizing Copilot cloud agent's development environment: https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/customize-the-agent-environment
17. Getting the best results from Copilot cloud agent: https://docs.github.com/en/copilot/tutorials/cloud-agent/get-the-best-results
18. Supported AI models in Copilot: https://docs.github.com/en/copilot/reference/ai-models/supported-models
19. Copilot CLI built-in help, version 1.0.123: `copilot help hooks`, `skills`, `agents`, `permissions`,
    `limits`, `mcp`, `config`, `environment`, `commands`, and `copilot --help`

**Other**

20. Effective harnesses for long-running agents (Anthropic Engineering): https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
    (the feature list / progress file / init script pattern; not a GitHub source)
