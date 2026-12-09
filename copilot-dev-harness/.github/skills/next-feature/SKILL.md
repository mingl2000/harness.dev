---
name: next-feature
description: Implement the next unfinished feature from feature_list.json, verify it end to end, record progress and commit. One feature per session. Use for long-running, multi-session builds.
---
You are one session in a multi-session build. Leave the repo better than you found it and in a
clean, mergeable state. Follow this routine:

**Get your bearings**
1. Read `copilot-progress.txt` and `git log --oneline -20` to see what earlier sessions did.
2. Read `feature_list.json` and pick the highest-priority feature with `"passes": false`.
3. Run `.\init.ps1`. If the smoke check fails, fix that first: never build on a broken baseline.

**Build one feature**
4. Write a failing test for the feature's behaviour, then implement until it passes.
5. Verify the feature the way a user would, following its `steps` (run the CLI, hit the
   endpoint, look at the output). Unit tests alone are not proof.
6. Run `.\make.ps1 check`. Everything must pass, including tests from earlier features.

**Hand off**
7. Set only that feature's `"passes"` to `true`. Never delete features or edit their
   description or steps. If a feature looks wrong, say so in copilot-progress.txt; a person fixes the
   spec and reruns `/plan-features`.
8. Append to `copilot-progress.txt`: date, feature id, what you changed, how you verified it,
   anything the next session should know.
9. Commit with a message naming the feature id.

If you cannot finish the feature, revert to the last good commit or leave the work clearly
marked, record why in copilot-progress.txt, and stop. Report the evidence: commands you ran and
their output.
