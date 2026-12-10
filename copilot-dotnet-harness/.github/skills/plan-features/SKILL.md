---
name: plan-features
description: Break SPEC.md into an ordered, testable feature list in feature_list.json for long-running or multi-session work. Run once per spec, before /next-feature.
disable-model-invocation: true
---
You are the initializer session for a multi-session build. Your job is to set up the
environment so that later sessions can make steady progress one feature at a time.

1. Read SPEC.md (or the spec path the user gives). If it is missing, stop and suggest the spec skill (`/spec`).
2. Write `feature_list.json`: a JSON array, ordered by priority and dependency, where each item is
   `{"id": "F-001", "category": "...", "description": "...", "steps": ["how to verify", ...], "passes": false}`.
   Make each feature small enough to finish and verify in one session, and make `steps`
   concrete checks (a test to write, a command and its expected output).
3. Make sure `init.ps1` brings the project to a runnable, testable state (restore, build, then a smoke
   check). Update it if this spec needs more (a dev server, a database, fixtures).
4. Append a dated entry to `copilot-progress.txt` saying the plan was created and how many
   features it has.
5. Commit these files with a descriptive message.

Later sessions may only flip `passes` to true. They must not remove features or rewrite
`description` or `steps`; if a feature is wrong, they note it in copilot-progress.txt for a human.
