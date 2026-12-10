# 0001. Adopt the GitHub Copilot dev harness for .NET and PowerShell

- Status: accepted
- Date: 2026-12-10

## Context
We build .NET services and tools in C# and automate with PowerShell. We want AI-assisted
development that is fast but still verifiable and safe for a team, using GitHub Copilot in
VS Code and Visual Studio day to day, the Copilot CLI for scripts, and Copilot on GitHub for
cloud tasks and pull request review.

## Decision
Keep all Copilot configuration under `.github/` (instructions, path-scoped instructions,
agents, skills, hooks), which VS Code's Copilot harness, the Copilot CLI and Copilot cloud agent
all read; Visual Studio reads the instructions, agents and skills. Write every script, including
the hooks, in PowerShell 7 so the harness needs nothing beyond the .NET SDK and pwsh on Windows,
Linux and macOS. `./build.ps1 check` is the single definition of done (dotnet format,
PSScriptAnalyzer, build with warnings as errors, xUnit, Pester), enforced by the agentStop hook
and CI on Linux and Windows. Code style lives in .editorconfig and analyzers, not in prompts.
Claude models (Sonnet 5.5 everyday, Opus 5.5 for planning and review, Haiku 5.5 for lookups) are
pinned where Copilot lets us choose. A human approves every merge.

## Consequences
- Each hook call starts pwsh (about half a second); acceptable for the safety it buys.
- Developers need PowerShell 7 even on Windows, where Windows PowerShell 5.1 is the default.
- Visual Studio doesn't document repository hooks; there, CI and code review enforce the checks.
- Model IDs live in scripts/Models.ps1, .github/copilot/settings.json and agent files.

## Alternatives considered
- Python hooks (as in the generic harness): one more runtime for .NET teams to install.
- Makefile: not available by default on Windows; build.ps1 works everywhere pwsh does.
- Prompt-only conventions: cheaper to set up but not enforceable.
