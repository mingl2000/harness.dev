#!/usr/bin/env python3
"""sessionStart hook: give the agent the repo's current state as `additionalContext`.

Branch, uncommitted changes, recent commits, the tail of copilot-progress.txt and how many
features in feature_list.json are still open. Cheap to compute, saves the agent a few tool calls.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

from hookio import project_dir, read_event, respond


def git(*args: str) -> str:
    result = subprocess.run(
        ["git", *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return result.stdout.strip() if result.returncode == 0 else ""


def main() -> int:
    event = read_event()
    os.chdir(project_dir(event))
    lines = [f"Branch: {git('branch', '--show-current') or '(unknown)'}"]
    status = git("status", "--short")
    lines.append("Uncommitted changes:\n" + status if status else "Working tree clean.")
    log = git("log", "--oneline", "-5")
    if log:
        lines.append("Recent commits:\n" + log)
    progress = Path("copilot-progress.txt")
    if progress.exists():
        tail = progress.read_text(encoding="utf-8").strip().splitlines()[-3:]
        lines.append("Last progress entries:\n" + "\n".join(tail))
    features = Path("feature_list.json")
    if features.exists():
        try:
            items = json.loads(features.read_text(encoding="utf-8"))
            left = [f["id"] for f in items if not f.get("passes")]
            lines.append(f"feature_list.json: {len(left)} open ({', '.join(left[:5])})")
        except (json.JSONDecodeError, KeyError, TypeError):
            lines.append("feature_list.json could not be parsed; fix it before /next-feature.")
    return respond({"additionalContext": "\n".join(lines)})


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"session_context: {exc}", file=sys.stderr)
        sys.exit(respond({}))
