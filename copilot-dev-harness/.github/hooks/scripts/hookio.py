"""Shared helpers for the Copilot hook scripts in this folder (standard library only).

Copilot sends one JSON event on stdin. Native camelCase events (preToolUse, postToolUse, ...)
use `toolName` / `toolArgs`; Claude-style PascalCase events use `tool_name` / `tool_input`.
`toolArgs` can arrive as a JSON string. These helpers accept every form, so the same script
works in VS Code (Copilot harness), Copilot CLI and Copilot cloud agent.
"""

from __future__ import annotations

import json
import os
import re
import sys
from typing import Any

# Copilot's file-changing tools are named edit, create, str_replace_editor, apply_patch; other
# clients use names like editFiles or create_file. Match on the verb rather than a fixed list.
EDIT_TOOL = re.compile(r"edit|write|create|patch|replace|insert", re.IGNORECASE)
SHELL_TOOL = re.compile(r"^(bash|shell|powershell|execute|run_in_terminal|runInTerminal)$", re.I)
PATH_KEYS = ("path", "file_path", "filePath", "filename", "file")
PATCH_HEADER = re.compile(r"^\*\*\* (?:Update|Add|Delete) File: (.+)$", re.MULTILINE)


def read_event() -> dict[str, Any]:
    try:
        data = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def tool_name(event: dict[str, Any]) -> str:
    return str(event.get("toolName") or event.get("tool_name") or "")


def tool_args(event: dict[str, Any]) -> dict[str, Any]:
    raw = event.get("toolArgs", event.get("tool_input", {}))
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except (json.JSONDecodeError, ValueError):
            return {"input": raw}
    return raw if isinstance(raw, dict) else {}


def edited_paths(event: dict[str, Any]) -> list[str]:
    """Paths a file-changing tool call touches (empty for other tools)."""
    if not EDIT_TOOL.search(tool_name(event)):
        return []
    args = tool_args(event)
    paths = [str(args[k]) for k in PATH_KEYS if isinstance(args.get(k), str)]
    for key in ("paths", "files", "filePaths"):
        value = args.get(key)
        if isinstance(value, list):
            paths += [str(v) for v in value if isinstance(v, str)]
    for value in args.values():  # apply_patch carries paths inside the patch text
        if isinstance(value, str):
            paths += [m.strip() for m in PATCH_HEADER.findall(value)]
    return paths


def shell_command(event: dict[str, Any]) -> str:
    if not SHELL_TOOL.match(tool_name(event)):
        return ""
    args = tool_args(event)
    return str(args.get("command") or args.get("cmd") or args.get("input") or "")


def project_dir(event: dict[str, Any]) -> str:
    return (
        os.environ.get("COPILOT_PROJECT_DIR")
        or os.environ.get("CLAUDE_PROJECT_DIR")
        or str(event.get("cwd") or ".")
    )


def respond(payload: dict[str, Any]) -> int:
    """Print the single JSON object Copilot reads from stdout and exit 0."""
    print(json.dumps(payload))
    return 0
