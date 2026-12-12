---
name: release
description: Deploy stage - prepare a release of the Function app up to the production gate - version, changelog, tag - so the pipeline deploys DEV, SIT, UAT and, after human approval, PRD. Use when the user asks to cut or ship a release.
disable-model-invocation: true
---
The agent does everything up to the production gate and nothing past it.

1. Be on `main`, clean, up to date with origin. Otherwise stop and ask.
2. `./build.ps1 check` and `./sdlc.ps1 status`. Every change merged since the last tag
   (`git log $(git describe --tags --abbrev=0)..HEAD --oneline`) must have an approved plan;
   list any commit without a `[<id>]` prefix and ask about it.
3. Choose the version (breaking = major, feature = minor, fixes = patch) and confirm it with
   the user. Update `<Version>` in src/TaskApp.Functions/TaskApp.Functions.csproj.
4. CHANGELOG.md: one line per change, `[<id>] title (external id)`, linking PRs.
5. Mark each released change shipped: `./sdlc.ps1 ship <id> -Version <version>` (plan.md gets
   `status: done`; the change moves to the Maintain stage).
6. Commit `release: v<version>` and create the tag `v<version>`. Push only when the user says so.
7. Tell the user what happens next: the tag starts .github/workflows/deploy-functions.yml,
   which deploys DEV and SIT automatically, then waits for the UAT and PRD environment
   approvers in GitHub. You never trigger or approve UAT/PRD runs (a hook denies it).
