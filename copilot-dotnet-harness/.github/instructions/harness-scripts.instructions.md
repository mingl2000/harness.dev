---
applyTo: ".github/hooks/**,scripts/**,.github/workflows/**,build.ps1,init.ps1"
---
- Hook scripts read one JSON event on stdin and print exactly one JSON object on stdout.
  Diagnostics go to stderr with `[Console]::Error.WriteLine`: under `pwsh -File`, Write-Warning
  and Write-Host land on stdout and corrupt the response.
- Accept both payload styles: camelCase (`toolName`, `toolArgs`) and snake_case (`tool_name`,
  `tool_input`); `toolArgs` may be a JSON string. Use the helpers in HookIO.psm1.
- Hooks always exit 0 and answer `{}` on any error: a crashing preToolUse hook denies every tool.
  Keep them fast and module-free. Every hook has tests in tests/powershell/Hooks.Tests.ps1.
- Model IDs come from scripts/Models.ps1. Never hard-code a model string in a script or workflow.
- Scripts that call `copilot -p` must pass explicit `--allow-tool`/`--deny-tool` rules; never
  `--allow-all` or `--yolo`.
