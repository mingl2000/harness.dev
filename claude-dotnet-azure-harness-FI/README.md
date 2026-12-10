# Claude Code harness for .NET on Azure (C# + PowerShell, Windows-first)

A repository template that sets up Claude Code for a .NET codebase written in C# with PowerShell
scripts and Bicep infrastructure, deployed to Azure.

- **Tell Claude what it can't see:** `CLAUDE.md`, path-scoped rules for C#, PowerShell, tests and
  Azure/Bicep, skills for repeatable jobs, and review agents.
- **Give it one check to run:** `./build.ps1 check` = dotnet format, PSScriptAnalyzer, bicep lint,
  `dotnet build` with warnings as errors, xUnit v3, Pester.
- **Enforce the few hard rules:** PowerShell 7 hooks that block secrets and generated files,
  stop Claude from signing in to Azure or touching production, ask before any other Azure write,
  format each edit, and run the check before Claude says it's done.
- **Use your Azure sign-in, never its own:** you run `Connect-AzAccount`; Claude, the scripts and
  the read-only Azure MCP server reuse that context.
- **Fit a shared Azure estate:** DEV/SIT/UAT/PRD each in their own subscription and resource
  group, resources across regions, names like `{prefix}{region}-{env}`, all described in
  `azure-environments.json`. `/discover-azure` and the `azure-explorer` agent map what other teams
  deployed and how environments drift; changes stay inside your resource group (Contributor), and
  role assignments, resource groups and policies are left to the teams that own them.

```powershell
./init.ps1                 # restore, install Pester + PSScriptAnalyzer, build, smoke test, tests
./build.ps1 install-azure  # Az modules (once)
# fill in azure-environments.json (subscriptions, resource groups, regions, prefixes)
Connect-AzAccount          # you, not Claude
claude                     # in Windows Terminal or the VS Code extension, at the repo root
```

Needs the .NET 10 SDK, PowerShell 7.4+ (`pwsh`), git, Claude Code, and for Azure work the Az
modules, the Bicep CLI and Node.js (Azure MCP). Read [docs/USAGE.md](docs/USAGE.md).

The sample app (`src/TaskApp.*`, `tools/TaskOps`, `infra/`) is there so every piece has something
real to work on. Replace it with your code; section 9 of the guide lists what to change.
