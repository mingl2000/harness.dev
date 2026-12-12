# Agent evals

Continuous evals for the agent setup (CLAUDE.md, skills, hooks, REVIEW.md). Each case is a real
past task with an accepted outcome, written as a prompt plus deterministic checks. The suite
runs headless (`./scripts/Invoke-AgentEvals.ps1`) whenever the agent configuration changes and
nightly (`.github/workflows/agent-evals.yml`), and a configuration change merges only if the
pass rate stays at or above `evals.passRate` in `sdlc/config.json`.

Grow it to 20-50 cases from your own history:
- every production incident adds a case (the `/incident` skill drafts it),
- every review finding that cites a policy more than once adds a case,
- keep cases small: one behaviour, checks that need no judgment.

Case format (`cases/<id>.json`):

```json
{
  "id": "E-005-...",
  "description": "what good looks like, one line",
  "source": "incident, PR or policy it came from",
  "branch": "chore/eval-x            (optional: branch to create in the worktree)",
  "change": "0001                    (optional: SDLC_CHANGE for the run)",
  "prompt": "the task as a person would type it",
  "maxTurns": 30,
  "checks": [
    { "type": "command", "run": "./build.ps1 test" },
    { "type": "fileMatches", "path": "src/...", "pattern": "regex" },
    { "type": "fileNotMatches", "path": "src/...", "pattern": "regex" },
    { "type": "outputMatches", "pattern": "regex on Claude's final answer" },
    { "type": "untouched", "paths": ["tests/*"] },
    { "type": "changed", "paths": ["tests/*"] }
  ]
}
```

Results go to `evals/results/` (git-ignored): `results.json` and `summary.md`.
