# Using the Claude Dev Harness

This guide explains how the template works, how to use it day to day, and how to adapt it.
Every practice here comes from Anthropic's published Claude Code documentation and engineering
blog posts; section references point to the [Sources](#sources) at the end.

**Contents**
1. [The idea in one paragraph](#1-the-idea-in-one-paragraph)
2. [First-time setup](#2-first-time-setup)
3. [Starting a brand-new project](#3-starting-a-brand-new-project)
4. [Daily workflow](#4-daily-workflow)
5. [CI and pull requests](#5-ci-and-pull-requests)
6. [Long-running and unattended work](#6-long-running-and-unattended-work)
7. [The components, one by one](#7-the-components-one-by-one)
8. [Models, effort and cost](#8-models-effort-and-cost)
9. [Adapting the template](#9-adapting-the-template)
10. [Troubleshooting](#10-troubleshooting)
11. [Sources](#sources)

---

## 1. The idea in one paragraph

Claude Code already does the right thing for most plain prompts. Setup pays off only where your
project has knowledge or rules Claude can't see in the code [1]. So the harness has three layers:

- **Tell Claude what it can't see**: a short `CLAUDE.md`, path-scoped rules, and skills for
  team procedures. These are guidance; Claude may decide one doesn't apply.
- **Give Claude a check to run**: `.\make.ps1 check` (ruff, mypy, pytest). Claude runs it as it works,
  a Stop hook enforces it before Claude finishes, and CI runs it again on every PR.
- **Enforce the few rules with no exceptions**: deny rules (never read `.env`) and hooks
  (never edit protected paths, always format). Keep this set small [1].

A human still approves every merge.

## 2. First-time setup

**Prerequisites:** Windows with PowerShell (7+ recommended), Python 3.10+ on PATH as `python`, git
(Git for Windows; Git Bash is optional, since hooks run without a shell), [Claude Code](https://code.claude.com/docs) (`claude`),
and optionally the GitHub CLI (`gh`).

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned   # once per machine, if scripts are blocked
git clone <this-template> my-project; cd my-project
Remove-Item -Recurse -Force .git; git init; git add -A; git commit -m "Start from Claude dev harness"
.\make.ps1 install     # or: .\make.ps1 install-ai  (adds the anthropic SDK for harness/review.py)
.\make.ps1 check
claude                 # accept the folder trust prompt so the committed allow rules apply
```

Using a virtual environment? Activate it first (`.venv\Scripts\Activate.ps1`) so `python` and
`taskapp` resolve to it in your shell, in Claude Code, and in the hooks. To point the scripts at a
specific interpreter without activating, set `$env:PY = '.venv\Scripts\python.exe'`.

Inside Claude Code, confirm the setup:

- `/context` shows `CLAUDE.md` loaded.
- `/hooks` lists the SessionStart, PreToolUse, PostToolUse and Stop hooks.
- `/agents` lists `reviewer`, `security-reviewer`, `codebase-scout`.
- Typing `/` lists the skills: `spec`, `plan-features`, `next-feature`, `release`, `write-adr`.

Personal preferences go in `CLAUDE.local.md` and `.claude/settings.local.json`; both are
gitignored [1].

**API credentials for scripts** (`.\make.ps1 review`, `harness/review.py`): run `ant auth login` once
on your machine, or set `ANTHROPIC_API_KEY`. Claude Code itself uses its own login.

## 3. Starting a brand-new project

Use this when the template is the starting point for a new product rather than an existing
codebase. Each phase writes a file that the next phase reads, and each phase starts in a fresh
session (`/clear`) so Claude works from what was written down, not from a long chat [1]:

| Phase | Tool | Output |
| --- | --- | --- |
| 1. Requirements | `/spec` | `SPEC.md` (or `specs/<area>.md`) |
| 2. Technology choices | plan mode + `/write-adr` | `docs/adr/0002-...` onward |
| 3. Architecture preferences | CLAUDE.md, `.claude/rules/`, hooks and checks | conventions, each where it is enforced |
| 4. Plan | `/plan-features <spec>`, per spec and after each spec change | `feature_list.json`, updated `init.ps1` |
| 5. Build | `/next-feature` | one verified, committed feature per session [5] |

Requirements come before technology, because the choice of stack depends on them: scale, where
it runs, budget, the team's skills.

### Step 0: copy the template

```powershell
Copy-Item -Recurse claude-dev-harness my-project; cd my-project
Remove-Item -Recurse -Force .git, .venv, .mypy_cache, .pytest_cache, .ruff_cache, *.egg-info -ErrorAction SilentlyContinue
git init; git add -A; git commit -m "Start from Claude dev harness"
```

Keep the sample app (`src/taskapp`) until your stack is chosen, so `.\make.ps1 check` and the
Stop hook keep working in the meantime.

### Step 1: requirements with `/spec`

```text
/spec An expense tracker for a 5-person team: log expenses with receipts, monthly report per
person, export CSV. Web UI, hosted on our Azure subscription.
```

Claude interviews you in small batches until it can write the spec without guessing [1], then
writes `SPEC.md`: Goal, Non-goals, Behaviour (numbered requirements), Edge cases, Acceptance
checks, Open questions.

- **`/spec` is optional.** It helps when you start from a rough idea. If the requirements
  already exist (a document, an issue, notes), write `SPEC.md` directly with the same sections,
  or paste them and ask *"turn this into SPEC.md using the /spec sections and list what's
  missing under Open questions"*. Later steps only read the file.
- **Constraints.** Answer the non-functional questions during the interview, or add a
  *Constraints* section to `.claude/skills/spec/SKILL.md`: scale, latency, security and
  compliance, hosting, budget, team skills, deadline. These drive most technology choices.
- **Acceptance checks** must be commands or observable results, not "works well". They become
  the `steps` in `feature_list.json` later.
- **Larger products:** one file per area, `specs/<area>.md`.

### Step 2: technology choices, one ADR per decision

Decide in roughly this order: language and runtime, framework, data store, hosting and
deployment, auth, then anything else that is expensive to reverse. Start each decision in plan
mode (Shift+Tab) so Claude researches and proposes before it writes anything [2]:

```text
Read SPEC.md, especially Constraints. Compare three options for the web backend (for example
FastAPI, Django, ASP.NET Core) against those constraints in a table. Recommend one, then
/write-adr with Status: proposed.
```

`/write-adr` follows `docs/adr/0000-template.md`: Context, Decision, Consequences, Alternatives
considered. Review each ADR yourself and set it to `accepted`. The ADRs record why the stack is
what it is, for people and for later Claude sessions.

**Then make the template match the stack.** These places must agree, or the Stop hook and CI
will check the wrong things. Ask Claude to change them in one task, and to delete `src/taskapp`
and its tests at the same time (keep `tests/test_hooks.py`):

| What | Where |
| --- | --- |
| Commands (install, lint, test, typecheck) | `make.ps1`, `CLAUDE.md` Commands |
| What "done" means | `CHECKS` in `.claude/hooks/quality_gate.py` |
| Formatting after each edit | `.claude/hooks/format_on_edit.py` (e.g. `prettier --write`, `dotnet format`) |
| Setup and smoke check | `init.ps1`, plus `pyproject.toml`, `package.json` or `.csproj` |
| CI | `.github/workflows/ci.yml` |
| Commands Claude may run without asking | `permissions.allow` in `.claude/settings.json` |

### Step 3: architecture preferences, each where it is enforced

Put each preference at the lightest level that still works. Everything in CLAUDE.md is loaded
in every session, so it has to stay short [1][6]:

| How strict | Where | Example |
| --- | --- | --- |
| Why we decided it | `docs/adr/NNNN-*.md` | Layered architecture: the domain has no framework imports, because... |
| Applies to every task | `CLAUDE.md`, one line pointing at the ADR | `- Layers: api -> services -> domain <- repositories. Domain imports nothing from api/ or db/ (ADR 0004).` |
| Applies to some files | `.claude/rules/<topic>.md` with `paths:` [6] | API conventions for `src/api/**`, migration rules for `migrations/**` |
| No exceptions | a hook, or a test or lint rule in `.\make.ps1 check` [1][9] | `PROTECTED` in `protect_paths.py`; an import-layering test |

A path-scoped rule, in the same form as `.claude/rules/tests.md`:

```markdown
---
paths:
  - "src/api/**/*.py"
---
- Endpoints validate input, call one service function, and map errors to HTTP. No DB access here.
- Every endpoint has request/response models; never return ORM objects.
- Raise domain exceptions; src/api/errors.py maps them to HTTP responses (ADR 0005).
```

- **Enforce what matters with a check, not a sentence.** If a rule must never break, make the
  quality gate fail when it does. A CLAUDE.md line is followed almost every time; a hook or a
  failing check every time [1].
- **Add a CLAUDE.md line only after correcting Claude about the same thing twice** (see
  [Adapting the template](#9-adapting-the-template)).
- **Whole-system overview** goes in `docs/architecture.md`; give CLAUDE.md a one-line pointer
  to it so Claude reads it when it needs to, instead of loading it every session.

### Step 4: plan with `/plan-features`

In a fresh session, run `/plan-features` for one spec (`/plan-features specs/billing.md`; the default is
`SPEC.md`). The first run turns it into an ordered `feature_list.json`, updates `init.ps1` for
the new stack, logs to `claude-progress.txt` and commits [5]. Make **F-001 a walking skeleton**: the
smallest end-to-end slice (app starts, one endpoint or screen, database connected, CI green), so
every later feature builds on a baseline that already runs. Review the list before building.

With several specs, run it once per spec. Each feature records the spec it came from
(`"spec": "specs/billing.md"`), so a run only touches that spec's features.

### Step 5: build

Run `/next-feature` once per session, or `.\scripts\run_unattended.ps1` on a branch (see
[Long-running and unattended work](#6-long-running-and-unattended-work)). Before each PR, have
the `reviewer` subagent check the diff against the spec. If an architecture question comes up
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
- **Build sessions still only flip `passes`.** If Claude finds a feature is wrong while
  building, it notes it in the progress log; you fix the spec and rerun `/plan-features`.

### What you end up with

```text
SPEC.md                    what and why: requirements, constraints, acceptance checks
docs/adr/0002..NNNN        how and why: stack and architecture decisions
docs/architecture.md       optional overview, read on demand
CLAUDE.md                  short: commands, plus one-line pointers to key ADRs
.claude/rules/*.md         conventions for specific folders
.claude/hooks, make.ps1    the rules that cannot be broken
feature_list.json          the plan; each feature with its verification steps
```

## 4. Daily workflow

### Small, clear change
Just ask, specifically. Name the file, the symptom and what "fixed" looks like [1]:

```text
users report `taskapp done 3` crashes when tasks.json is empty. look at store.py, write a
failing test that reproduces it, then fix it
```

Claude edits, the PostToolUse hook formats each file, and when Claude tries to finish the Stop
hook runs the same checks as `.\make.ps1 check`; if anything fails Claude gets the output and keeps going. Ask for
evidence (the commands it ran and their output), not just "tests pass" [1].

### Bigger or fuzzy feature: spec, fresh session, build, review
1. **Spec.** `/spec` makes Claude interview you and write `SPEC.md` [1].
2. **Fresh context.** `/clear`, so the build starts clean with a written definition of done [1].
3. **Build.** `implement SPEC.md`. For something risky, ask Claude to plan first and review the
   plan before it writes code (Shift+Tab cycles to plan mode) [2].
4. **Review with fresh eyes.** `have the reviewer subagent compare the diff against SPEC.md`.
   The reviewer is read-only and hasn't seen your conversation, which is what makes it useful.
   It reports correctness gaps and skips style on purpose [1].
5. **Commit and PR.** Claude can write the commit and open the PR with `gh`; `git push` is in
   the `ask` list so you confirm it.

### Steering
Watch the first minute. `Esc` stops Claude and keeps its work; `Esc Esc` / `/rewind` rolls back
code or conversation; after two failed corrections, `/clear` and write a better prompt [1].
Use `/clear` between unrelated tasks; it is free and keeps answers focused [1].

### Parallel work
Run separate tasks in separate git worktrees so edits don't collide: `claude -w feature-auth` [1].
`.worktreeinclude` lists gitignored files (like `.env`) to copy into each worktree, and
`.\init.ps1` makes a fresh worktree runnable.

## 5. CI and pull requests

Three workflows, all in `.github/workflows/`:

| Workflow | Trigger | What it does |
| --- | --- | --- |
| `ci.yml` | push to main, every PR | `.\make.ps1 check` on `windows-latest`, Python 3.10 and 3.13, plus hook self-tests. Make this a required check. |
| `claude-code-review.yml` | PR opened/updated | Runs Anthropic's official `code-review` plugin through `anthropics/claude-code-action@v1` and posts inline comments [3]. |
| `claude.yml` | `@claude` in an issue or PR comment | Interactive mode: answer questions, implement an issue, fix a review comment [3]. |
| `sdk-review.yml` | manual (optional) | Same idea using `harness/review.py` and the Claude API directly, for when you can't install the GitHub App. |

**Setup (quick):** inside Claude Code run `/install-github-app`. It installs the Claude GitHub
App, stores the secret and can add workflow files (keep ours: choose to configure secrets only
if asked to overwrite `claude.yml`) [3].

**Setup (manual):** install the [Claude GitHub App](https://github.com/apps/claude), then add a
repository secret: `ANTHROPIC_API_KEY` (from the Claude Console) or `CLAUDE_CODE_OAUTH_TOKEN`
(run `claude setup-token`; then switch the workflow input to `claude_code_oauth_token`) [3].

**Then protect `main`:** require the `CI` check and at least one human approval. Claude's review
is advisory. This mirrors the guidance that a person has the last word on merges [1].

Anthropic teams describe automating PR comments through GitHub Actions in exactly this way [4].
The workflows set `--max-turns`, timeouts and concurrency groups to cap cost, as the GitHub
Actions docs recommend [3].

## 6. Long-running and unattended work

### The multi-session harness
For work bigger than one session (a whole spec, a migration), the template uses the pattern from
Anthropic's "Effective harnesses for long-running agents" [5]:

| File | Role |
| --- | --- |
| `feature_list.json` | Ordered list of small features, each with verification `steps` and `"passes": false`. Sessions may only flip `passes`. |
| `claude-progress.txt` | Append-only log: what each session did, how it verified it, notes for the next one. |
| `init.ps1` | Brings any checkout to a runnable state and runs a smoke test. |
| git history | Each session ends with a descriptive commit, so bad work can be reverted. |

Flow:
1. `/spec` to write `SPEC.md`.
2. `/plan-features [spec]` (the "initializer" session) turns a spec into features in
   `feature_list.json`, checks `init.ps1`, logs and commits. Rerun it for each spec and after a
   spec changes; it only touches that spec's features. It is user-invoked only (`disable-model-invocation: true`).
3. `/next-feature`, once per fresh session (the "coding agent"): read progress and git log,
   pick the top unfinished feature, run `init.ps1`, test-first implementation, verify like a
   user would, `.\make.ps1 check`, flip `passes`, log, commit. One feature per session [5].

The sample `feature_list.json` has three features for the sample app so you can try it now.

### Running Claude unattended
`.\scripts\run_unattended.ps1 [-MaxSessions 5]` loops `claude -p "/next-feature"` in fresh sessions
on the current branch (it refuses to run on `main`). Before you start any unattended run, answer
the five questions from the best-practices guide [1]:

1. **What does done look like?** All features in `feature_list.json` pass.
2. **Can it check its own work?** `.\make.ps1 check`, the Stop hook, and each feature's `steps`.
3. **What can it touch?** `--permission-mode dontAsk` with an explicit `--allowedTools` list
   (no push), on a branch or worktree.
4. **What stops it?** `--max-turns` per session and `max_sessions` for the loop. Add
   `--max-budget-usd` if you want a spend cap.
5. **Who signs off?** You: read `claude-progress.txt` and `git log`, then open a PR, which gets
   CI and Claude review, and a human approves the merge.

Try it on one session first, read the transcript (`.claude-run-1.json`), fix the prompt or the
skill, then let it run longer [1]. Anthropic teams describe the same "write code, run tests,
iterate" autonomous loop [4].

## 7. The components, one by one

### CLAUDE.md
Loaded into every session, so every line costs attention on every task [1]. Ours holds only what
Claude can't work out from the code: exact commands (including how to run one test), a few
conventions, workflow decisions, gotchas. Rules of thumb from the docs [1][6]:
- Test each line: could Claude find this by reading the code, and would it look? If yes, cut it.
- Don't describe the architecture or file layout; Claude reads the repo.
- Don't add IMPORTANT or ALL CAPS. If a line keeps being missed, the file is too long or the
  rule belongs in a hook.
- Stay well under 200 lines. `/init` can draft one; `/doctor` suggests cuts.

### Path-scoped rules (`.claude/rules/`)
Rules with a `paths:` filter load only when Claude works on matching files [1]. `tests.md`
applies to `tests/**`, `harness-scripts.md` to `harness/**`. Add one per area of your codebase
instead of growing CLAUDE.md.

### Skills (`.claude/skills/<name>/SKILL.md`)
Team procedures and knowledge. Claude sees only each skill's name and description until it needs
one, so they are lighter on context than CLAUDE.md [1][7]. Skills with side effects
(`release`, `plan-features`) set `disable-model-invocation: true`, so they run only when you type
the slash command [1].

| Skill | Purpose |
| --- | --- |
| `/spec` | Interview you, write SPEC.md. |
| `/plan-features` | One spec → `feature_list.json`: creates the list, or adds and updates that spec's features. |
| `/next-feature` | One feature per session, verified and committed. |
| `/release` | Version bump, changelog, tag, push tag. |
| `/write-adr` | Record a decision in `docs/adr/`. |

### Subagents (`.claude/agents/`)
Useful for parallel work, keeping noisy output out of the main conversation, and a fresh
reviewer that hasn't seen your reasoning. They cost extra tokens and don't make the same task
smarter [1][8].
- `reviewer`: tools limited to Read/Grep/Glob and read-only git, so it can't edit; that limit is
  enforced by Claude Code, not requested in a prompt [1]. Reviews against the spec, skips style.
- `security-reviewer`: same idea, on Opus, focused on exploitable issues.
- `codebase-scout`: Haiku, for simple lookups, which the docs suggest to save cost [1].

### Hooks (`.claude/hooks/`, wired in `settings.json`)
Hooks are deterministic: Claude Code runs them every time, whatever the model decides [1][9].

| Hook | Event | Behaviour |
| --- | --- | --- |
| `session_context.ps1` | SessionStart | Prints branch, uncommitted files and recent commits into context. |
| `protect_paths.py` | PreToolUse (Edit/Write) | Exit 2 blocks edits to `migrations/*`, `src/*/_generated/*`, `*.lock`. |
| `format_on_edit.py` | PostToolUse (Edit/Write) | `ruff format` + `ruff check --fix`; reports unfixable lint back to Claude. |
| `quality_gate.py` | Stop | If the tree has changes, runs ruff, mypy and pytest; exit 2 sends failures back so Claude keeps working. Claude Code caps consecutive blocks so it can't loop forever [1]. `HARNESS_STOP_GATE=0` disables it. |

`tests/test_hooks.py` tests every hook, so a broken hook fails CI rather than a session.

### Permissions (`settings.json`)
- `allow`: the check commands and read-only git, so Claude doesn't stop to ask. These apply after
  each person accepts the folder trust prompt [1].
- `ask`: `git push`, `gh pr merge`.
- `deny`: reading `.env` and `secrets/`. Deny rules hold in every permission mode, including
  auto mode [1].
Interactive sessions start in auto mode, whose classifier already blocks things like force pushes
and production deploys [1]; that is why the template doesn't add hooks for those. For OS-level
isolation, turn on the sandbox with `/sandbox` [1].

### `harness/`
- `models.py`: the only place harness scripts read model IDs and review effort from.
- `review.py`: reviews a git diff with the Claude API (streaming, `output_config.effort`, and
  server-side refusal fallback on Opus/Sonnet). `.\make.ps1 review` runs it on your branch; exit code 1
  means blocking issues.

## 8. Models, effort and cost

- Claude Code defaults to **Opus 5.5 at medium effort** on most plans [1]. Raise effort
  (`/effort high` or `xhigh`) for subtle bugs, flaky tests and schema changes; lower it
  (`/effort low`) for quick back-and-forth; keep `max` for hard unattended problems [1].
  For one tricky prompt, include `ultrathink` instead of changing the setting [1].
- **Sonnet 5.5** costs less on routine work: `/model sonnet` [1].
- **Haiku 5.5** fits subagents doing simple jobs [1].
- Phrases like "think hard" or "be thorough" are ordinary text, not switches; effort is the
  control [1]. "Be ambitious" does help when you want the fuller version of a feature [1].
- Check `/usage` to see where tokens went. `/clear` between tasks; keep MCP servers you don't use
  disabled [1].

## 9. Adapting the template

1. **Replace the sample app.** Delete `src/taskapp` and its tests, add your code, and update
   `pyproject.toml`.
2. **Other languages.** Keep the structure; change the commands in three places that must agree:
   `make.ps1` (or `package.json` scripts), `CLAUDE.md` Commands, and `quality_gate.py` CHECKS.
   Add a branch in `format_on_edit.py` (e.g. `prettier --write`, `gofmt -w`, `rustfmt`).
3. **Protected paths.** Edit `PROTECTED` in `protect_paths.py` and its test cases.
4. **CLAUDE.md.** Rewrite it for your project. Add a line only after you have corrected Claude
   about the same thing twice [1].
5. **Skills.** Turn your team's runbooks (deploy, incident triage, migration review) into
   skills. Anthropic teams describe keeping runbooks and troubleshooting guides in markdown for
   Claude in a similar way [4].
6. **Tools.** If Claude needs your issue tracker or dashboards, prefer a CLI (it will read
   `--help`), otherwise add an MCP server to `.mcp.json` [1].
7. **Org-wide policy** belongs in managed settings, which no project file can override [1].

## 10. Troubleshooting

| Symptom | Fix |
| --- | --- |
| Allow rules ignored, many permission prompts | Accept the folder trust prompt; project `allow` rules wait for it [1]. |
| Hooks don't run | `/hooks` to inspect; make sure `python` runs real Python (not the Microsoft Store stub: turn off its *App execution alias*) and `powershell.exe` is on PATH. |
| `make.ps1` / `init.ps1` "cannot be loaded" | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, or run `powershell -ExecutionPolicy Bypass -File .\make.ps1 check`. |
| Stop hook keeps blocking on something unrelated | Fix the failing check, or `$env:HARNESS_STOP_GATE = '0'; claude` for an exploratory session. |
| `@claude` doesn't respond | GitHub App installed? Secret set? Commenter has write access? Mention is exactly `@claude` [3]. |
| CI doesn't run on Claude's commits | Don't pass `github_token: ${{ secrets.GITHUB_TOKEN }}` to the action [3]. |
| Claude keeps ignoring a CLAUDE.md line | The file is too long, or the rule needs a hook [1]. |

## Sources

All guidance above is drawn from these public Anthropic sources (retrieved December 2026).
Anything not covered by them (exact file names like `quality_gate.py`, the sample app) is this
template's own choice.

1. Best practices for Claude Code (docs): https://code.claude.com/docs/en/best-practices
2. Claude Code: Best practices for agentic coding (Anthropic Engineering blog): https://www.anthropic.com/engineering/claude-code-best-practices
3. Claude Code GitHub Actions (docs): https://code.claude.com/docs/en/github-actions and https://github.com/anthropics/claude-code-action
4. How Anthropic teams use Claude Code: https://claude.com/blog/how-anthropic-teams-use-claude-code
5. Effective harnesses for long-running agents (Anthropic Engineering blog): https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
6. Memory and CLAUDE.md (docs): https://code.claude.com/docs/en/memory
7. Skills (docs): https://code.claude.com/docs/en/skills
8. Subagents (docs): https://code.claude.com/docs/en/sub-agents
9. Hooks reference (docs): https://code.claude.com/docs/en/hooks
