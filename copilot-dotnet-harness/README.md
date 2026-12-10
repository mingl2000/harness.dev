# Copilot dev harness for .NET (C# + PowerShell)

A repository template that sets up GitHub Copilot (VS Code, Visual Studio, Copilot CLI and
Copilot on GitHub) for a .NET codebase written in C# with PowerShell scripts, using Claude models
where Copilot lets you choose.

- **Tell Copilot what it can't see:** `.github/copilot-instructions.md`, path-scoped
  instructions for C#, PowerShell and tests, skills, and custom agents.
- **Give it one check to run:** `./build.ps1 check` = dotnet format, PSScriptAnalyzer,
  `dotnet build` with warnings as errors, xUnit v3, Pester.
- **Enforce the few hard rules:** PowerShell 7 hooks that block edits to generated code,
  migrations, lock files and secrets, format each edited file, and run the check before Copilot
  says it's done.

```powershell
./init.ps1           # restore, save Pester + PSScriptAnalyzer to .tools/modules, build, smoke test, tests
./build.ps1 check    # the quality gate (same as CI and the agentStop hook)
code .
```

Needs the .NET 10 SDK, PowerShell 7.4+ (`pwsh`, also on Windows), git, and a Copilot plan.
Read [docs/USAGE.md](docs/USAGE.md) for setup, daily workflow, CI and unattended runs.

The sample app (`src/TaskApp.*`, `tools/TaskOps`) is there so every piece has something real to
work on. Replace it with your code; section 9 of the guide lists what to change.
