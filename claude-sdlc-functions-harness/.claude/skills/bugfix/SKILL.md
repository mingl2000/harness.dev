---
name: bugfix
description: Fix a defect the AI-native way - reproduce it with a failing test, confirm it fails for the expected reason, commit it, lock the tests, then fix the code without touching the test. Use for any bug report, failing request, or incident root cause.
argument-hint: "<bug description, error, or App Insights problem id>"
---
Fix: $ARGUMENTS

1. If there is no change for this bug yet: `./sdlc.ps1 new '<bug title>' -Kind bugfix`, switch to
   the branch it prints, and write intent.md (problem, evidence, expected behaviour). For a
   production incident use /incident instead, which also adds an eval.
2. Reproduce: write the smallest test that shows the bug (xUnit in tests/TaskApp.Tests, or Pester
   for PowerShell). Run it and confirm it fails *for the expected reason* (the assertion about
   the bug, not a compile error or setup problem). Show the failure output.
3. Commit the test alone: `git commit -m "[<id>] failing test: <bug>"`.
4. Lock the tests: `./sdlc.ps1 lock-tests <id>`. From now on the Guard-Sdlc hook denies edits to
   tests/. If you later believe the test is wrong, stop and ask a human; only they can run
   `./sdlc.ps1 unlock-tests`.
5. Write plan.md (/plan-change): the cause, the files, risks, and the locked test as the proof. A human
   approves it (intent too, if not yet accepted).
6. After approval, fix the code until the locked test and `./build.ps1 check` pass. Commit as
   `[<id>] fix: <bug>`.
7. Ask a human to unlock the tests before the PR merges (CI fails while a lock is committed),
   then /review-change.
