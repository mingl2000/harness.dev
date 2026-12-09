#!/usr/bin/env python3
"""Stop hook: before Claude says "done", run the fast checks. If they fail, keep it working.

Exit code 2 on a Stop hook prevents Claude from stopping and shows stderr to Claude.
Claude Code caps how many times in a row a Stop hook may block (see the hooks docs), so a
check Claude truly cannot fix will not loop forever. Turns that changed nothing in the
working tree (questions, reviews) skip the checks.
Disable locally with HARNESS_STOP_GATE=0.
"""

from __future__ import annotations

import os
import subprocess
import sys

# The same commands CLAUDE.md lists, so Claude and the gate agree on "done".
CHECKS = [
    [sys.executable, "-m", "ruff", "check", "."],
    [sys.executable, "-m", "mypy"],
    [sys.executable, "-m", "pytest", "-x", "-q", "--no-header"],
]


def changed_files() -> bool:
    result = subprocess.run(
        ["git", "status", "--porcelain"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    # Outside a git repo, assume something changed.
    return result.returncode != 0 or bool(result.stdout.strip())


def main() -> int:
    if os.environ.get("HARNESS_STOP_GATE", "1") == "0":
        return 0
    sys.stdin.read()  # drain the hook's JSON input; this gate doesn't need it
    os.chdir(os.environ.get("CLAUDE_PROJECT_DIR", "."))
    if not changed_files():
        return 0  # nothing edited (e.g. a pure Q&A turn): don't spend time on checks

    for cmd in CHECKS:
        try:
            result = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=300,
                check=False,
            )
        except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
            print(f"quality gate skipped {' '.join(cmd)}: {exc}", file=sys.stderr)
            continue
        if result.returncode != 0:
            tail = "\n".join((result.stdout + result.stderr).strip().splitlines()[-40:])
            print(
                f"Quality gate failed: `{' '.join(cmd)}`.\n{tail}\n"
                "Fix these before finishing, or explain why they cannot be fixed.",
                file=sys.stderr,
            )
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
