---
name: evals
description: Test stage - run or extend the agent evals (evals/cases) that gate changes to CLAUDE.md, skills, hooks and REVIEW.md. Use when the agent configuration changes, when an incident or repeated review finding should become a regression case, or when asked about eval pass rate.
argument-hint: "[run | add <description>]"
---
Request: $ARGUMENTS

Run:
1. `./scripts/Invoke-AgentEvals.ps1` (or `-Case E-00X*` for one). Each case runs headless Claude
   Code in a throwaway worktree and runs deterministic checks. Needs `claude` on PATH and a
   login or ANTHROPIC_API_KEY; it costs tokens, so say how many cases will run first.
2. Report evals/results/summary.md: pass rate vs the gate in sdlc/config.json, and for each
   failure the check that failed and what the agent did instead.

Add a case:
1. Start from a real task with an accepted outcome (a merged PR, an incident, a review finding).
2. Write `evals/cases/E-<next>-<slug>.json` (format in evals/README.md): the prompt as a person
   would type it, and checks that need no judgment (command, fileMatches, untouched, ...).
3. Run just that case twice. A case that is flaky or that passes before the fix proves nothing:
   tighten it. Commit as `[<id>] eval: <slug>` with the change it came from.
