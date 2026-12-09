"""Self-tests for the Claude Code hooks, so a broken hook fails CI instead of a session."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
HOOKS = ROOT / ".claude" / "hooks"


def run_hook(name: str, payload: dict[str, object], **env: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(HOOKS / name)],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        env={**os.environ, "CLAUDE_PROJECT_DIR": str(ROOT), **env},
        check=False,
    )


@pytest.mark.parametrize(
    ("path", "blocked"),
    [
        ("migrations/0001_init.sql", True),
        ("src/taskapp/_generated/client.py", True),
        ("uv.lock", True),
        ("src/taskapp/store.py", False),
        ("<outside>/elsewhere/migrations/x.sql", False),
    ],
)
def test_protect_paths(path: str, blocked: bool) -> None:
    outside = Path(ROOT.anchor) / "outside-repo"
    file_path = (
        path.replace("<outside>", str(outside)) if path.startswith("<") else str(ROOT / path)
    )
    result = run_hook("protect_paths.py", {"tool_input": {"file_path": file_path}})
    assert result.returncode == (2 if blocked else 0), result.stderr


def test_protect_paths_tolerates_bad_input() -> None:
    result = subprocess.run(
        [sys.executable, str(HOOKS / "protect_paths.py")],
        input="not json",
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0


@pytest.mark.skipif(shutil.which("ruff") is None, reason="ruff not installed")
def test_format_on_edit_formats_python(tmp_path: Path) -> None:
    target = tmp_path / "ugly.py"
    target.write_text("x=[1,2 ,3]\n")
    result = run_hook("format_on_edit.py", {"tool_input": {"file_path": str(target)}})
    assert result.returncode == 0, result.stderr
    assert target.read_text() == "x = [1, 2, 3]\n"


@pytest.mark.skipif(shutil.which("ruff") is None, reason="ruff not installed")
def test_format_on_edit_reports_unfixable_issues(tmp_path: Path) -> None:
    target = tmp_path / "bad.py"
    target.write_text("print(undefined_name)\n")
    result = run_hook("format_on_edit.py", {"tool_input": {"file_path": str(target)}})
    assert result.returncode == 2
    assert "F821" in result.stderr


def test_format_on_edit_ignores_non_python(tmp_path: Path) -> None:
    target = tmp_path / "notes.md"
    target.write_text("# hi\n")
    assert run_hook("format_on_edit.py", {"tool_input": {"file_path": str(target)}}).returncode == 0


def test_quality_gate_can_be_disabled() -> None:
    assert run_hook("quality_gate.py", {}, HARNESS_STOP_GATE="0").returncode == 0


def test_quality_gate_skips_clean_tree(tmp_path: Path) -> None:
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    result = subprocess.run(
        [sys.executable, str(HOOKS / "quality_gate.py")],
        input="{}",
        capture_output=True,
        text=True,
        check=False,
        env={**os.environ, "CLAUDE_PROJECT_DIR": str(tmp_path)},
    )
    assert result.returncode == 0, result.stderr


def test_quality_gate_blocks_on_failing_check(tmp_path: Path) -> None:
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    (tmp_path / "broken.py").write_text("import os\n")  # ruff F401: unused import
    result = subprocess.run(
        [sys.executable, str(HOOKS / "quality_gate.py")],
        input="{}",
        capture_output=True,
        text=True,
        check=False,
        env={**os.environ, "CLAUDE_PROJECT_DIR": str(tmp_path)},
    )
    assert result.returncode == 2
    assert "Quality gate failed" in result.stderr


def test_settings_json_is_valid_and_points_at_existing_hooks() -> None:
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text())
    for groups in settings["hooks"].values():
        for group in groups:
            for hook in group["hooks"]:
                # Exec form (no shell): the script path is one of the args.
                scripts = [a for a in hook["args"] if "/.claude/hooks/" in a]
                assert len(scripts) == 1, hook
                script = scripts[0].split("/.claude/hooks/")[1]
                assert (HOOKS / script).exists(), script
