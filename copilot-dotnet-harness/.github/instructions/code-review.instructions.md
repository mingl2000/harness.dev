---
applyTo: "**"
excludeAgent: "cloud-agent"
---
# Review focus (used by Copilot code review)
- Report correctness problems first: wrong behaviour, unhandled errors, data loss, security
  issues, broken public contracts, tests that don't assert what they claim.
- C#: null-safety holes hidden with `!`, blocking on async (`.Result`, `.Wait()`), missing
  CancellationToken flow, disposable objects not disposed, culture-sensitive parsing or
  formatting of data, new `#pragma warning disable` without a reason.
- PowerShell: missing `$LASTEXITCODE` checks after native commands, `Invoke-Expression`,
  unquoted paths or string-built paths, state-changing functions without ShouldProcess.
- Check every new behaviour has a test (xUnit or Pester) and tests use TempDb / $TestDrive.
- Flag any change to feature_list.json other than flipping `passes` to true, and any package
  version added outside Directory.Packages.props.
- Flag hard-coded model IDs outside scripts/Models.ps1, .github/copilot/settings.json and
  .github/agents/.
- Skip style and formatting: dotnet format, the analyzers and PSScriptAnalyzer own those, and CI
  enforces them.
