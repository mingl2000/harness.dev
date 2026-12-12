---
name: build
description: Build stage, step 2 - implement an approved plan.md step by step with tests first and a green ./build.ps1 check after each step, committing as [id]. Use after the plan is approved.
argument-hint: "[change id]"
---
Implement change $ARGUMENTS (default: the active change from the branch).

1. `./sdlc.ps1 status`: the plan must be `approved`. If the Guard-Sdlc hook blocks an edit, do
   not work around it; report the stage and who needs to act.
2. Follow plan.md's Order of work. For each step: write the failing test, run it and see it fail
   for the expected reason, implement, run `./build.ps1 check`. Commit with the change id first:
   `git commit -m "[<id>] <what>"` (the flow metrics depend on this prefix).
3. Stay inside the plan. If you need a file the plan does not list, or the design must change,
   stop and say so: the plan is updated (and re-approved) rather than silently drifting.
   `./sdlc.ps1 drift` shows the difference.
4. Function code rules: thin adapters over TaskApp.Core, `AuthorizationLevel.Function` unless the
   spec says otherwise, ProblemDetails errors, `[LoggerMessage]` logging, settings through
   configuration and Key Vault references, managed identity for Azure access.
5. Infra: edit Bicep and run /bicep-whatif DEV. Never deploy from here except DEV/SIT with the
   user's explicit go-ahead; UAT and PRD go through the pipeline.
6. When every step is done: run the Proof of completion checks, then /review-change.
