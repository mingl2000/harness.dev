# Existing project workflow (dev harness)

A checklist for updating or adding features in a project that is already partly built.
For a brand-new project, see [NEW-PROJECT-WORKFLOW.md](NEW-PROJECT-WORKFLOW.md).

**Pick a path:**

| Situation | Path |
| --- | --- |
| Project already has the harness (`feature_list.json`, specs, `claude-progress.txt`) | [A](#a-project-already-uses-the-harness) |
| Project doesn't have the harness yet | [B](#b-project-doesnt-use-the-harness-yet), then A |
| The change fits in one session | [C](#c-small-change-one-session-any-project) |

**Rule of thumb:** one session's work → C. Several sessions → spec + `/plan-features` + `/next-feature`.

**Habits:** start each step in a fresh session (`/clear`). Never build on a broken baseline.
Change the plan only through the spec and `/plan-features`.

---

## A. Project already uses the harness

**First, every time:**

- [ ] `.\init.ps1` passes
- [ ] `.\make.ps1 check` passes
- [ ] Read `claude-progress.txt` and `git log --oneline -10` to see where things stand
- [ ] On a feature branch (or `claude -w <name>` for a worktree), not `main`

**Then, by kind of change:**

| Change | Steps |
| --- | --- |
| Update an existing feature | 1. Edit the spec that covers it (`SPEC.md` or `specs/<area>.md`)<br>2. `/plan-features <that spec>`: unbuilt feature is updated in place; built feature gets a "Change F-00N" feature appended<br>3. `/next-feature` |
| Add to an existing area | 1. Add the requirement to that area's spec<br>2. `/plan-features <that spec>`<br>3. `/next-feature` |
| A new area | 1. `/spec`, save as `specs/<area>.md`<br>2. `/plan-features specs/<area>.md`<br>3. `/next-feature` |

- [ ] Spec edited directly (don't rerun `/spec` on an existing spec: it rewrites the file)
- [ ] `/plan-features` output reviewed: added / updated / "Change" IDs, and any features
      listed as no longer in the spec (you decide what to do with those)
- [ ] `/next-feature` repeated until the new features have `"passes": true`
- [ ] Then go to [Finish](#finish)

---

## B. Project doesn't use the harness yet

Add the harness to the project first. Spec only the change, not the whole existing system.

**1. Copy the harness pieces in** (from `claude-dev-harness`):

- [ ] `.claude/` (settings, hooks, rules, skills, agents)
- [ ] `CLAUDE.md`, `make.ps1`, `init.ps1`, `.gitattributes`
- [ ] `claude-progress.txt` (clear the sample entry), `docs/adr/0000-template.md`
- [ ] `.github/workflows/` (CI and Claude review), `.github/pull_request_template.md`
- [ ] `feature_list.json` containing `[]`
- [ ] `tests/test_hooks.py` (hook self-tests); **not** `src/taskapp` or the sample tests

**2. Adapt them to the existing code:**

- [ ] Run `/init` (built into Claude Code) to draft a `CLAUDE.md` from the code; merge it with
      the template's and keep it short
- [ ] `make.ps1`: the project's real install / lint / format / typecheck / test commands
- [ ] `.claude/hooks/quality_gate.py` CHECKS: the same checks
- [ ] `.claude/hooks/format_on_edit.py`: the project's formatter
- [ ] `.claude/hooks/protect_paths.py` PROTECTED: generated code, applied migrations, lockfiles
- [ ] `init.ps1`: install + a smoke check of the real app
- [ ] `.github/workflows/ci.yml`: runs `./make.ps1 check`
- [ ] `.claude/settings.json` allow list: the project's commands

**3. Get a working baseline:**

- [ ] `.\make.ps1 check` passes on the current code before adding anything
- [ ] If old code fails lint or type checks: fix it, or narrow the checks (for example, mypy
      only on new folders) and record that in an ADR

**4. Optional but useful:**

- [ ] ADRs for important decisions already made (framework, data store, layering), so Claude
      doesn't "fix" them
- [ ] `.claude/rules/<topic>.md` for conventions that apply to specific folders

**5. Commit the harness setup on its own**, then follow [path A](#a-project-already-uses-the-harness)
with a spec for just the new or changed feature.

---

## C. Small change (one session, any project)

No feature list needed.

**Clear fix:** ask directly, naming the file, the symptom and what "fixed" looks like:

```text
<command> crashes when <condition>. Look at <file>, write a failing test that reproduces it,
then fix it.
```

**A bit fuzzy:**

```text
/spec <idea>, save as specs/<name>.md
/clear
implement specs/<name>.md
```

- [ ] For anything risky, ask for a plan first (plan mode, Shift+Tab) and review it
- [ ] The Stop hook keeps Claude working until `.\make.ps1 check` passes
- [ ] Ask for evidence: the commands it ran and their output
- [ ] Then go to [Finish](#finish)

---

## Finish

- [ ] `have the reviewer subagent compare the diff against <spec>`
- [ ] Open the PR; CI and the Claude review run; a person approves the merge

## When things go sideways

| Situation | Do this |
| --- | --- |
| Baseline is broken before you start | Fix it first, in its own commit |
| A feature looks wrong mid-build | The session notes it in `claude-progress.txt`; you fix the spec and rerun `/plan-features` |
| Architecture question mid-build | Stop and write an ADR (`/write-adr`) before continuing |
| Claude keeps ignoring a convention | Corrected twice? Add one line to `CLAUDE.md`, or make it a check |
| Stop hook blocks on something unrelated | Fix the check, or `$env:HARNESS_STOP_GATE = '0'` for an exploratory session |

**Copilot harness:** same steps; see the equivalents table at the end of
[NEW-PROJECT-WORKFLOW.md](NEW-PROJECT-WORKFLOW.md#copilot-harness-equivalents).
