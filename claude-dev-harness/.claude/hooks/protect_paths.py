#!/usr/bin/env python3
"""PreToolUse hook for Edit/Write: block edits to paths that must never be hand-edited.

This is the "rule with zero exceptions" pattern from Anthropic's Claude Code best
practices: a CLAUDE.md line is followed almost every time; a hook is followed every time.
Keep the list short. If something is only a preference, put it in CLAUDE.md instead.

Exit code 2 blocks the tool call and shows stderr to Claude.
"""

from __future__ import annotations

import json
import os
import sys
from fnmatch import fnmatch
from pathlib import Path

# Glob patterns relative to the repo root. Edit for your project.
PROTECTED = [
    "migrations/*",  # applied migrations are immutable; add a new one instead
    "src/*/_generated/*",  # generated code: change the generator, not the output
    "*.lock",  # lockfiles change through the package manager only
]


def is_protected(file_path: str, root: str) -> str | None:
    try:
        rel = Path(file_path).resolve().relative_to(Path(root).resolve()).as_posix()
    except ValueError:
        return None  # outside the repo: not our concern
    return next((p for p in PROTECTED if fnmatch(rel, p)), None)


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    file_path = payload.get("tool_input", {}).get("file_path", "")
    root = os.environ.get("CLAUDE_PROJECT_DIR", payload.get("cwd", "."))
    pattern = is_protected(file_path, root) if file_path else None
    if pattern:
        print(
            f"{file_path} matches protected pattern '{pattern}' "
            "(see .claude/hooks/protect_paths.py). Change the source of truth instead.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
