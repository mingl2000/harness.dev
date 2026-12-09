#!/usr/bin/env python3
"""preToolUse hook: deny edits to protected paths and any tool use that touches .env files.

This is the "rule with zero exceptions" layer: an instruction is followed most of the time, a
hook every time. Keep the lists short; preferences belong in .github/copilot-instructions.md.

Copilot denies a tool call when this hook prints
{"permissionDecision": "deny", "permissionDecisionReason": "..."}; {} means "no opinion".
A crashing preToolUse hook also denies the call, so every error path below answers {}.
"""

from __future__ import annotations

import re
import sys
from fnmatch import fnmatch
from pathlib import Path

from hookio import (
    PATH_KEYS,
    edited_paths,
    project_dir,
    read_event,
    respond,
    shell_command,
    tool_args,
)

# Glob patterns relative to the repo root. Edit for your project.
PROTECTED = [
    "migrations/*",  # applied migrations are immutable; add a new one instead
    "src/*/_generated/*",  # generated code: change the generator, not the output
    "*.lock",  # lockfiles change through the package manager only
]
# Secrets: never read, edit or cat these. .env.example is fine.
SECRET = re.compile(r"(^|[\s/\\'\"=])\.env(\.(?!example\b)[\w.-]+)?($|[\s'\"])")


def protected_pattern(file_path: str, root: str) -> str | None:
    path = Path(file_path)
    if not path.is_absolute():
        path = Path(root) / path
    try:
        rel = path.resolve().relative_to(Path(root).resolve()).as_posix()
    except ValueError:
        return None  # outside the repo: not our concern
    return next((p for p in PROTECTED if fnmatch(rel, p)), None)


def deny(reason: str) -> int:
    return respond({"permissionDecision": "deny", "permissionDecisionReason": reason})


def main() -> int:
    event = read_event()
    root = project_dir(event)
    for file_path in edited_paths(event):
        pattern = protected_pattern(file_path, root)
        if pattern:
            return deny(
                f"{file_path} matches protected pattern '{pattern}' "
                "(see .github/hooks/scripts/protect_paths.py). Change the source of truth instead."
            )
    # Paths any tool reads or writes, plus shell commands. File *contents* are not scanned, so
    # editing .gitignore to add ".env" is fine.
    args = tool_args(event)
    touched = [shell_command(event), *(str(args[k]) for k in PATH_KEYS if k in args)]
    touched += edited_paths(event)
    if any(SECRET.search(text) for text in touched if text):
        return deny(".env files hold secrets and are off limits. Use .env.example for names.")
    return respond({})


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # never let a hook bug block every tool call
        print(f"protect_paths: {exc}", file=sys.stderr)
        sys.exit(respond({}))
