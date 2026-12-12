# Commands (PowerShell 7: `pwsh`; on Windows run from a pwsh terminal)
- Fresh checkout or worktree to a working state: `./init.ps1`
- All checks (what CI and the Stop hook run): `./build.ps1 check`
  (dotnet format --verify-no-changes, PSScriptAnalyzer, bicep lint, dotnet build, dotnet test, Pester)
- Build: `./build.ps1 build`. Warnings are errors (Directory.Build.props).
- C# tests: `./build.ps1 test`; one test: `./build.ps1 test -Filter '*Add_creates_task*'`;
  one class: `dotnet test --project tests/TaskApp.Tests --filter-class 'TaskApp.Tests.TasksFunctionsTests'`
- PowerShell tests: `./build.ps1 pester`; one file: `Invoke-Pester tests/powershell/AzHarness.Tests.ps1`
- Format: `./build.ps1 format`. Bicep: `bicep build infra/main.bicep`, `bicep lint infra/main.bicep`
- Run Functions locally: `func start --script-root src/TaskApp.Functions` (needs Azure Functions Core Tools + Azurite)
- SDLC state: `./sdlc.ps1 status`; new change: `./sdlc.ps1 new '<title>' [-Kind bugfix]`;
  plan drift: `./sdlc.ps1 drift`; PR gate (CI runs it): `./sdlc.ps1 verify -Base origin/main`
- Agent evals: `./scripts/Invoke-AgentEvals.ps1` (headless Claude, costs tokens; ask first)

# Layout
- TaskApp.slnx: src/TaskApp.Core (domain + TaskStore),
  src/TaskApp.Functions (Azure Functions, isolated worker, ASP.NET Core integration),
  tests/TaskApp.Tests (xUnit v3 on Microsoft.Testing.Platform).
- infra/: Bicep (main.bicep + modules/regional.bicep + main.<env>.bicepparam), resource-group scope.
  tools/AzHarness: Azure helper module. azure-environments.json: environments + naming (see below).
  tools/Sdlc: the SDLC loop as code (stages, gates, metrics, control bands).
  tests/powershell: Pester tests (also for the hooks).
- changes/<id>-<slug>/: intent.md, spec.md, plan.md per change. sdlc/: config.json, templates/,
  control-bands.json. evals/cases: agent evals. REVIEW.md: review policy.
- .NET SDK pinned in global.json; package versions only in Directory.Packages.props.

# Azure: environments
- azure-environments.json defines DEV/SIT/UAT/PRD: each is ONE subscription + ONE resource group,
  with resources in several regions. PRD is production. Read it before any Azure work.
- Names follow `{prefix}{region}-{env}` (prefix per resource type, region code per location,
  env code per environment; storage has no dashes). Build and parse names with
  Get-HarnessResourceName / ConvertFrom-HarnessResourceName; never hard-code full names.
- Most resources and ALL permissions are owned by other teams. The user is Contributor on each
  resource group, nothing above it: no role assignments, no resource groups, no subscription-scope
  deployments, policy or locks. When one is needed, write the request for the user to send.
- What exists where: docs/azure/environments.md (generated; refresh with /discover-azure).
  Explore read-only with Resource Graph (Search-AzGraph -Subscription) or the azure-explorer agent.

# Azure: sign-in and safety (hard rules)
- The user signs in to Azure themselves with `Connect-AzAccount` (corporate login). NEVER run
  Connect-AzAccount, az login, azd auth login, Get-AzAccessToken or anything that signs in, out
  or mints tokens. If Azure calls fail with auth errors or the session note says "Not signed in",
  stop and ask the user to sign in, then continue. A hook enforces this.
- Use Az PowerShell (`Get-Az*`, `Invoke-AzOperationalInsightsQuery`) for Azure work: it reuses the
  user's sign-in. The Azure CLI (`az`) has a separate login and usually is NOT signed in.
  The `azure` MCP server is read-only and uses the same Az PowerShell sign-in.
- Check the target first: `Get-AzContext` (or the session-start note). Never switch the user's
  subscription; scripts take `-Environment <ENV>` and switch only for their own run.
- Never deploy to or change production. Infra changes: edit Bicep, run
  `./scripts/Invoke-BicepWhatIf.ps1 -Environment <ENV>`, show the what-if, and stop. Only
  `./scripts/Deploy-Infra.ps1` deploys, only to environments with allowWrite (DEV/SIT by default),
  and only when the user asks. A hook enforces production and allowWrite.

# Conventions
- TaskItem is pure (no I/O); all file access goes through TaskStore. Inject TimeProvider for time.
- Functions are thin adapters (parse, validate, call Core, map to status codes) with unit tests
  that call the method with a DefaultHttpContext request. See TasksFunctions + TasksFunctionsTests.
- New behaviour needs a test. When fixing a bug, write the failing test first.
- Tag what the repo's Bicep creates with workload, environment, managedBy.
- No secrets in code, appsettings*.json, Bicep or parameters: managed identity first, Key Vault
  references second. local.settings.json is git-ignored; edit local.settings.sample.json.
- Add NuGet packages with `dotnet add <project> package <name>`; never hand-edit packages.lock.json.
- Detailed rules for C#, PowerShell, Bicep and tests: .claude/rules/ (loaded for matching files).
- Claude model IDs live only in scripts/Models.ps1 and the `model:` lines in .claude/agents/*.md.

# Workflow: the AI-native SDLC (hard rules; hooks and CI enforce them)
Every stage commits an artifact the next stage reads. You draft; humans approve.
1. Plan: new work starts as `changes/<id>-<slug>/intent.md` (/intent) on branch
   `change/<id>-<slug>`. The product owner accepts it.
2. Design: `spec.md` from the accepted intent, checked against the policy skills (/spec).
   Concerns go to their owners before build. Bugfix/incident changes skip this.
3. Build: `plan.md` in plan mode (/plan-change): files, order, risks, proof of completion.
   NO edits to src/ or infra/ until a human approves plan.md (Guard-Sdlc hook). Then /build:
   tests first, `./build.ps1 check` after each step, commits prefixed `[<id>]`. Stay inside
   the plan; if it must change, stop and say so.
   Bugs: /bugfix. Failing test first, confirm it fails for the right reason, commit it,
   `./sdlc.ps1 lock-tests <id>`, then fix without touching tests/.
4. Test: `./build.ps1 check` is the definition of done. Changes to CLAUDE.md, .claude/,
   REVIEW.md, sdlc/ or evals/ must keep the agent evals at or above the gate (/evals).
5. Deploy: /review-change runs REVIEW.md's three passes with read-only agents; a human approves
   the PR. Releases (/release) tag and stop: the pipeline deploys DEV and SIT, people approve
   UAT and PRD. You never start or approve UAT/PRD deploys.
6. Maintain: control bands (scripts/Test-ControlBand.ps1) and scans decide by tier; incidents
   become an incident intent.md plus a new eval (/incident).
- Never write `status: accepted|approved` or `approved-by:`, and never run
  `./sdlc.ps1 approve` or `unlock-tests`. Approved artifacts are frozen.
- No change in flight? Small maintenance goes on a `chore/` (or deps/, docs/, release/)
  branch; anything else starts with /intent. Ask /sdlc for where things stand.
- Source of truth: sdlc/config.json says which system holds work items (linkage: the
  `external:` id in front matter, commit SHAs and PR links on the other side).
- Other skills: /discover-azure, /add-function-endpoint, /bicep-whatif, /triage-appinsights,
  /azure-context, /write-adr. Policies (loaded when relevant): policy-security,
  policy-compliance, policy-api-design, policy-azure-functions.
- Report evidence: the commands you ran and their output, not just "tests pass".

# Gotchas
- The Stop hook runs `./build.ps1 check` when the working tree has changes and sends failures
  back to you. Set HARNESS_STOP_GATE=0 to turn it off for exploratory sessions.
- Hooks need PowerShell 7 (`pwsh`) on PATH, also on Windows.
- Gates are code: tools/Sdlc/Sdlc.psm1 (Test-SdlcEditAllowed). A denied edit means the change
  is not at that stage yet; report who must act instead of working around it.
- TASKAPP_DB overrides the default tasks.json path; tests must use TempDb (C#) or $TestDrive (Pester).
- Pester tests never touch Azure: they stub Az cmdlets, use tests/powershell/fixtures/
  azure-environments.test.json (HARNESS_AZURE_CONFIG) and HARNESS_AZURE_CONTEXT_JSON.
