#!/usr/bin/env python3
"""postToolUse hook: auto-format and lint-fix any Python file the agent just changed.

Keeps diffs clean without the agent spending tokens on formatting. Lint errors ruff cannot fix
go back to the agent as `additionalContext`; the edit itself stays.
Add branches for other languages (prettier, gofmt, rustfmt...) as your stack grows.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

from hookio import edited_paths, project_dir, read_event, respond


def main() -> int:
    event = read_event()
    root = Path(project_dir(event))
    ruff = shutil.which("ruff")
    targets = [root / p for p in edited_paths(event) if p.endswith(".py")]
    targets = [p for p in targets if p.exists()]
    if ruff is None or not targets:
        return respond({})  # tooling not installed yet, or nothing to format

    files = [str(p) for p in targets]
    subprocess.run([ruff, "format", "--quiet", *files], check=False, capture_output=True)
    subprocess.run([ruff, "check", "--fix", "--quiet", *files], check=False, capture_output=True)
    result = subprocess.run(
        [ruff, "check", "--output-format=concise", *files],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        return respond(
            {"additionalContext": f"ruff found issues it could not auto-fix:\n{result.stdout}"}
        )
    return respond({})


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"format_on_edit: {exc}", file=sys.stderr)
        sys.exit(respond({}))
