---
paths: [".claude/hooks/**", "scripts/**", ".github/workflows/**", "build.ps1", "init.ps1", "tools/AzHarness/**", "tools/Sdlc/**", "sdlc.ps1"]
---
- Hooks are run as `pwsh -NoProfile -NonInteractive -File <script>` (exec form in
  .claude/settings.json). They read one JSON event on stdin (`tool_name`, `tool_input`, `cwd`,
  `session_id` ...) and print at most one JSON object on stdout. Use the helpers in HookIO.psm1.
- Diagnostics go to stderr with `[Console]::Error.WriteLine`: under `pwsh -File`, Write-Warning,
  Write-Host and Az module warnings land on stdout and corrupt the response. Hooks that load Az
  modules set `$WarningPreference = 'SilentlyContinue'`.
- Hooks always exit 0 and print nothing on any error, so a hook bug never blocks every tool call.
  Every hook has tests in tests/powershell/Hooks.Tests.ps1.
- Nothing here signs in to Azure. Scripts call `Assert-HarnessAzureContext` and stop with sign-in
  guidance when there is no context; per-environment work goes through Invoke-HarnessInEnvironment
  (`-ForWrite` before any change), which switches subscription for the process only and restores it.
- Model IDs come from scripts/Models.ps1. Scripts that call `claude -p` pass an explicit
  `--allowedTools` list and `--permission-mode dontAsk`; never `--dangerously-skip-permissions`.
- SDLC rules live in tools/Sdlc (Test-SdlcEditAllowed is the gate both Guard-Sdlc and
  `sdlc.ps1 verify` use). Change a rule there, add a test in tests/powershell/Sdlc.Tests.ps1,
  and an agent eval if it changes what Claude may do.
