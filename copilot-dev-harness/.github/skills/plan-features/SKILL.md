---
name: plan-features
description: Turn one spec (SPEC.md or specs/<area>.md) into features in feature_list.json. The first run creates the list; later runs add new features and update unbuilt ones for that spec only. Run it for each spec, and again whenever a spec changes, before /next-feature.
disable-model-invocation: true
---
You plan a multi-session build: create or update `feature_list.json` from one spec, so that
later sessions can make steady progress one feature at a time. Handle one spec per run.

1. Read the spec the user names (`/plan-features specs/billing.md`); default to `SPEC.md`. If it
   is missing, stop and suggest the spec skill (`/spec`).
2. Read `feature_list.json`, `copilot-progress.txt` and `git log --oneline -20`.
   - **New list:** if the file is missing, empty, or holds only the template's three sample-app
     features (taskapp `list --sort created`, `edit`, `archive`), replace it and number from F-001.
   - **Existing list:** this spec's features are the ones whose `"spec"` equals this spec's path
     (features without a `"spec"` field belong to `SPEC.md`). Leave every other feature alone.
3. Go through the spec's requirements and handle each one:
   - **New** (no feature covers it): append a feature, numbered after the highest existing ID.
   - **Changed, not built yet** (`"passes": false`): update its `description` and `steps` in
     place. Keep its `id` and position.
   - **Changed, already built** (`"passes": true`): do not edit it; its `passes` would then claim
     behaviour nobody has verified. Append a new feature for the change ("Change F-004: ...").
   - **Unchanged:** leave it as it is.
   - **No longer in the spec:** do not delete it. List it in your report and the progress entry
     for a human to decide.
4. Each feature has this shape:
   `{"id": "F-001", "spec": "specs/billing.md", "category": "...", "description": "...", "steps": ["how to verify", ...], "passes": false}`.
   Make each one small enough to finish and verify in one session, order new ones by dependency,
   and make `steps` concrete checks (a test to write, a command and its expected output). In a
   new list, make F-001 a walking skeleton: the smallest slice that runs end to end. If a feature
   needs an unbuilt one, say so in its description ("needs F-007").
5. Check the result: the file parses as JSON, and `git diff feature_list.json` shows no change
   to other specs' features, none to features with `"passes": true`, and nothing removed.
6. Make sure `init.ps1` brings the project to a runnable, testable state (install, then a smoke
   check). Update it if this spec needs more (a dev server, a database, fixtures), then run
   `.\init.ps1`.
7. Append a dated entry to `copilot-progress.txt`: the spec, which IDs were added, updated or
   appended as changes, and anything left for a human to decide.
8. Commit with a message naming the spec and the IDs, for example
   `Plan specs/billing.md: add F-013..F-018, update F-009`.

Only this skill, run by a person, changes features. Build sessions (`/next-feature`) may only
flip `passes` to true; if a feature is wrong, they note it in copilot-progress.txt so a person can
fix the spec and rerun `/plan-features` for it.
