# New project workflow (dev harness)

A checklist for starting a new project from `claude-dev-harness` (or `copilot-dev-harness`).
Full details: section 3 of `docs/USAGE.md` in either template.
For a project that is already partly built, see [EXISTING-PROJECT-WORKFLOW.md](EXISTING-PROJECT-WORKFLOW.md).

**Habits:** start each step in a fresh session (`/clear` in Claude Code, a new chat in VS Code
Copilot) so it works from the files, not an old conversation. Change the plan only through the
spec and `/plan-features`.

---

## 0. Copy the template

```powershell
Copy-Item -Recurse claude-dev-harness my-project; cd my-project
Remove-Item -Recurse -Force .git, .venv, .mypy_cache, .pytest_cache, .ruff_cache, *.egg-info -ErrorAction SilentlyContinue
git init; git add -A; git commit -m "Start from Claude dev harness"
claude    # accept the folder trust prompt
```

- [ ] Template copied, committed, and opened in Claude Code

## 1. Spec: `/spec`

```text
/spec <rough idea>                      -> SPEC.md
/spec <idea>, save as specs/<area>.md   -> one file per area
```

- [ ] One spec per area (or write `SPEC.md` yourself if the requirements already exist)
- [ ] Constraints covered: scale, hosting, security, budget, team skills, deadline
- [ ] Acceptance checks are commands or observable results
- [ ] Nothing under *Open questions* blocks the build

## 2. Technology and architecture (new projects only)

For each decision (language, framework, data store, hosting, auth), use plan mode (Shift+Tab):

```text
Read SPEC.md, especially Constraints. Compare 3 options for <decision> in a table.
Recommend one, then /write-adr with Status: proposed.
```

- [ ] One ADR per decision in `docs/adr/`, reviewed and set to `accepted`
- [ ] Template updated to the stack, in one task: `make.ps1`, `CLAUDE.md` Commands,
      `.claude/hooks/quality_gate.py` CHECKS, `format_on_edit.py`, `init.ps1`, `ci.yml`,
      allow list in `.claude/settings.json`
- [ ] Sample app `src/taskapp` and its tests removed (keep `tests/test_hooks.py`)
- [ ] `.\make.ps1 check` passes
- [ ] Conventions placed where they are enforced:
  - every task: one line in `CLAUDE.md` pointing to the ADR
  - some folders: `.claude/rules/<topic>.md` with `paths:`
  - must never break: a test, lint rule or hook in `.\make.ps1 check`

## 3. Plan: `/plan-features <spec>`

```text
/plan-features                    -> uses SPEC.md
/plan-features specs/<area>.md    -> once per area
```

- [ ] Run once per spec/area (first run creates `feature_list.json`, later runs add that area's features)
- [ ] F-001 is a walking skeleton: the smallest slice that runs end to end
- [ ] Every feature has concrete `steps` (a test to write, a command and expected output)
- [ ] List reviewed before building

## 4. Build: `/next-feature`

```text
/next-feature                                        -> one feature per session
.\scripts\run_unattended.ps1 -MaxSessions 3          -> unattended, on a branch only
```

- [ ] Repeat until every feature has `"passes": true`
- [ ] Each session: init, failing test, implement, verify, `.\make.ps1 check`, flip `passes`, log, commit
- [ ] Check `claude-progress.txt` and `git log --oneline` between sessions

## 5. Review and PR

- [ ] `have the reviewer subagent compare the diff against SPEC.md`
- [ ] Open the PR; CI and the Claude review run; a person approves the merge

---

## When things change

| Situation | Do this |
| --- | --- |
| A requirement changed | Edit the spec, then rerun `/plan-features <spec>` (adds new, updates unbuilt, appends "Change F-00N" for built ones, never deletes) |
| A new area | `/spec` → `specs/<area>.md`, then `/plan-features specs/<area>.md` |
| A feature looks wrong mid-build | The session notes it in `claude-progress.txt`; you fix the spec and rerun `/plan-features` |
| Architecture question mid-build | Stop and write an ADR (`/write-adr`) before continuing |

**Don't:** rerun `/spec` on an existing spec (it rewrites the file), or edit `feature_list.json`
by hand during a build.

## Copilot harness equivalents

| Claude Code | Copilot (`copilot-dev-harness`) |
| --- | --- |
| `CLAUDE.md` | `.github/copilot-instructions.md` |
| `.claude/rules/*.md` (`paths:`) | `.github/instructions/*.instructions.md` (`applyTo:`) |
| plan mode (Shift+Tab) | `planner` agent (VS Code) or `/plan` (CLI) |
| `.claude/hooks/` | `.github/hooks/harness.json` + `scripts/` |
| `claude-progress.txt` | `copilot-progress.txt` |
| `reviewer` subagent | `reviewer` agent |
| `/clear` | new chat (VS Code) or `/clear` (CLI) |
