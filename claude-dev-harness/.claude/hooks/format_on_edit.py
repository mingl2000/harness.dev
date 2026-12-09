#!/usr/bin/env python3
"""PostToolUse hook for Edit/Write: auto-format and lint-fix the file Claude just changed.

Keeps diffs clean without Claude spending tokens on formatting. Remaining lint errors are
reported back to Claude (exit 2 on PostToolUse shows stderr to Claude; the edit stays).
Add branches for other languages (prettier, gofmt, rustfmt...) as your stack grows.
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path


def find_ruff() -> str | None:
    """ruff on PATH, else the binary shipped with the ruff package for this interpreter."""
    found = shutil.which("ruff")
    if found:
        return found
    try:
        from ruff.__main__ import find_ruff_bin  # type: ignore[import-not-found]

        return str(find_ruff_bin())
    except (ImportError, FileNotFoundError):
        return None


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    file_path = payload.get("tool_input", {}).get("file_path", "")
    if not file_path.endswith(".py") or not Path(file_path).exists():
        return 0
    ruff = find_ruff()
    if ruff is None:
        return 0  # tooling not installed yet; don't block

    subprocess.run([ruff, "format", "--quiet", file_path], check=False)
    subprocess.run([ruff, "check", "--fix", "--quiet", file_path], check=False)
    result = subprocess.run(
        [ruff, "check", "--output-format=concise", file_path],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    if result.returncode != 0:
        print(f"ruff found issues it could not auto-fix:\n{result.stdout}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
