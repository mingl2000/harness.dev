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

# Layout
- TaskApp.slnx: src/TaskApp.Core (domain + TaskStore), src/TaskApp.Cli (console),
  src/TaskApp.Functions (Azure Functions, isolated worker, ASP.NET Core integration),
  tests/TaskApp.Tests (xUnit v3 on Microsoft.Testing.Platform).
- infra/: Bicep (main.bicep + main.<env>.bicepparam). tools/AzHarness: Azure helper module.
  tools/TaskOps: sample module. tests/powershell: Pester tests (also for the hooks).
- .NET SDK pinned in global.json; package versions only in Directory.Packages.props.

# Azure: sign-in and safety (hard rules)
- The user signs in to Azure themselves with `Connect-AzAccount` (corporate login). NEVER run
  Connect-AzAccount, az login, azd auth login, Get-AzAccessToken or anything that signs in, out
  or mints tokens. If Azure calls fail with auth errors or the session note says "Not signed in",
  stop and ask the user to sign in, then continue. A hook enforces this.
- Use Az PowerShell (`Get-Az*`, `Invoke-AzOperationalInsightsQuery`) for Azure work: it reuses the
  user's sign-in. The Azure CLI (`az`) has a separate login and usually is NOT signed in.
  The `azure` MCP server is read-only and uses the same Az PowerShell sign-in.
- Check the target first: `Get-AzContext` (or the session-start note). Never switch subscription
  without asking.
- Never deploy to or change production. Infra changes: edit Bicep, run
  `./scripts/Invoke-BicepWhatIf.ps1 -Environment <env>`, show the what-if, and stop. Only
  `./scripts/Deploy-Infra.ps1` deploys, only to dev/test/stage, and only when the user asks.
- Production patterns live in azure-guard.json. Treat anything matching them as read-only.

# Conventions
- TaskItem is pure (no I/O); all file access goes through TaskStore. Inject TimeProvider for time.
- Functions are thin adapters (parse, validate, call Core, map to status codes) with unit tests
  that call the method with a DefaultHttpContext request. See TasksFunctions + TasksFunctionsTests.
- New behaviour needs a test. When fixing a bug, write the failing test first.
- Azure resource names: `<abbr>-<workload>-<env>-<region>[-<nn>]` (func-taskapp-dev-eus2),
  storage without dashes (sttaskappdeveus2). Use Get-HarnessResourceName; Bicep follows the same rule.
  Tag everything with workload, environment, managedBy.
- No secrets in code, appsettings*.json, Bicep or parameters: managed identity first, Key Vault
  references second. local.settings.json is git-ignored; edit local.settings.sample.json.
- Add NuGet packages with `dotnet add <project> package <name>`; never hand-edit packages.lock.json.
- Detailed rules for C#, PowerShell, Bicep and tests: .claude/rules/ (loaded for matching files).
- Claude model IDs live only in scripts/Models.ps1 and the `model:` lines in .claude/agents/*.md.

# Workflow
- Non-trivial work: plan first (plan mode or the `planner` agent), then build. Specs go in
  SPEC.md or specs/; architecture decisions in docs/adr/.
- Repeatable jobs are skills: /add-function-endpoint, /bicep-whatif, /triage-appinsights,
  /azure-context, /next-feature, /spec, /plan-features, /write-adr, /release.
- Multi-session work uses feature_list.json + claude-progress.txt (see /next-feature).
  Only flip `passes`; never delete features or edit their steps.
- Before opening a PR, have the `reviewer` agent check the diff (and `infra-reviewer` for infra/).
- Report evidence: the commands you ran and their output, not just "tests pass".

# Gotchas
- The Stop hook runs `./build.ps1 check` when the working tree has changes and sends failures
  back to you. Set HARNESS_STOP_GATE=0 to turn it off for exploratory sessions.
- Hooks need PowerShell 7 (`pwsh`) on PATH, also on Windows.
- TASKAPP_DB overrides the default tasks.json path; tests must use TempDb (C#) or $TestDrive (Pester).
- Pester tests never touch Azure: they mock Get-AzContext or set HARNESS_AZURE_CONTEXT_JSON.
