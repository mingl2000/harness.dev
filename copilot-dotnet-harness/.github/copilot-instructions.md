# Commands (PowerShell 7: `pwsh`; on Windows run them from a pwsh terminal)
- Fresh checkout or worktree to a working state: `./init.ps1`
- All checks (what CI and the agentStop hook run): `./build.ps1 check`
  (dotnet format --verify-no-changes, PSScriptAnalyzer, dotnet build, dotnet test, Pester)
- Build: `./build.ps1 build`. Warnings are errors (Directory.Build.props).
- C# tests: `./build.ps1 test`; one class: `dotnet test --project tests/TaskApp.Tests --filter-class 'TaskApp.Tests.CliTests'`;
  one test: `./build.ps1 test -Filter '*Done_with_unknown_id*'`
- PowerShell tests: `./build.ps1 pester`; one file: `Invoke-Pester tests/powershell/TaskOps.Tests.ps1`
- Format: `./build.ps1 format`. Run the app: `dotnet run --project src/TaskApp.Cli -- --db <path> list`

# Layout
- TaskApp.slnx: src/TaskApp.Core (domain + TaskStore), src/TaskApp.Cli (console front end),
  tests/TaskApp.Tests (xUnit v3 on Microsoft.Testing.Platform).
- tools/TaskOps: sample PowerShell module; tests/powershell: Pester tests (also for the hooks).
- .NET SDK pinned in global.json; package versions only in Directory.Packages.props.

# Conventions
- TaskItem is pure (no I/O); all file access goes through TaskStore. Inject TimeProvider for time.
- New behaviour needs a test. When fixing a bug, write the failing test first.
- C# and PowerShell rules: see .github/instructions/csharp.instructions.md and powershell.instructions.md.
- Add NuGet packages with `dotnet add <project> package <name>`; never hand-edit packages.lock.json.
- Copilot model IDs live only in scripts/Models.ps1, .github/copilot/settings.json and the
  `model:` lines in .github/agents/*.agent.md.

# Workflow
- Non-trivial work: plan first (planner agent or `/plan`), then build. Specs go in SPEC.md or
  specs/; architecture decisions in docs/adr/.
- Multi-session work uses feature_list.json + copilot-progress.txt (see the next-feature skill).
  Only flip `passes`; never delete features or edit their steps.
- Before opening a PR, have the `reviewer` agent check the diff against the spec.
- Report evidence: the commands you ran and their output, not just "tests pass".

# Gotchas
- An agentStop hook runs `./build.ps1 check` when the working tree has changes and sends failures
  back to you. Set HARNESS_STOP_GATE=0 to turn it off for exploratory sessions.
- Hooks need PowerShell 7 (`pwsh`) on PATH, also on Windows.
- TASKAPP_DB overrides the default tasks.json path; tests must use TempDb (C#) or $TestDrive (Pester).
