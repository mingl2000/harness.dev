---
applyTo: ".github/hooks/**,scripts/**,.github/workflows/**"
---
- Hook scripts read one JSON event on stdin and print one JSON object on stdout; diagnostics go
  to stderr. Accept both payload styles: camelCase (`toolName`, `toolArgs`) and Claude-style
  (`tool_name`, `tool_input`). `toolArgs` may be a JSON string.
- Keep hooks fast and dependency-free (standard library only). Every hook has a test in
  tests/test_hooks.py.
- Model IDs come from scripts/models.ps1. Never hard-code a model string in a script or workflow.
- Scripts that call `copilot -p` must pass explicit `--allow-tool`/`--deny-tool` rules; never
  `--allow-all` or `--yolo`.
