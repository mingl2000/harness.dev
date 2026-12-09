#!/usr/bin/env python3
"""agentStop hook: before the agent says "done", run the checks. If they fail, keep it working.

Printing {"decision": "block", "reason": "..."} makes Copilot take another turn with `reason`
as the prompt. Copilot itself stops after 8 blocks in a row; this gate gives up sooner
(MAX_BLOCKS) so a check the agent truly cannot fix doesn't burn credits. Turns that changed
nothing in the working tree (questions, reviews) skip the checks.
Disable locally with HARNESS_STOP_GATE=0.
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
from pathlib import Path

from hookio import project_dir, read_event, respond

# The same commands .github/copilot-instructions.md lists, so the agent and the gate agree.
CHECKS = [
    # Run tools through this interpreter: no dependence on a venv's Scripts folder being on PATH.
    [sys.executable, "-m", "ruff", "check", "."],
    [sys.executable, "-m", "ruff", "format", "--check", "."],
    [sys.executable, "-m", "mypy"],
    [sys.executable, "-m", "pytest", "-x", "-q", "--no-header"],
]
MAX_BLOCKS = int(os.environ.get("HARNESS_STOP_GATE_MAX", "3"))


def changed_files() -> bool:
    result = subprocess.run(
        ["git", "status", "--porcelain"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return result.returncode != 0 or bool(result.stdout.strip())


def counter_file(session: str) -> Path:
    safe = "".join(c for c in session if c.isalnum() or c in "-_") or "default"
    return Path(tempfile.gettempdir()) / f"copilot-quality-gate-{safe}.count"


def first_failure() -> str | None:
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
            return f"`{' '.join(cmd)}` failed:\n{tail}"
    return None


def main() -> int:
    if os.environ.get("HARNESS_STOP_GATE", "1") == "0":
        return respond({})
    event = read_event()
    os.chdir(project_dir(event))
    counter = counter_file(str(event.get("sessionId") or event.get("session_id") or ""))
    if not changed_files():
        counter.unlink(missing_ok=True)
        return respond({})  # nothing edited (a pure Q&A turn): don't spend time on checks

    failure = first_failure()
    if failure is None:
        counter.unlink(missing_ok=True)
        return respond({})
    blocks = int(counter.read_text() or 0) if counter.exists() else 0
    if blocks >= MAX_BLOCKS:
        counter.unlink(missing_ok=True)
        print(f"quality gate: still failing after {blocks} retries; handing back", file=sys.stderr)
        return respond({})
    counter.write_text(str(blocks + 1))
    return respond(
        {
            "decision": "block",
            "reason": f"Quality gate (make.ps1 check) failed. {failure}\n"
            "Fix these before finishing, or explain why they cannot be fixed.",
        }
    )


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"quality_gate: {exc}", file=sys.stderr)
        sys.exit(respond({}))
