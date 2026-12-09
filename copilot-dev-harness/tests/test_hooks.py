"""Self-tests for the Copilot hooks, so a broken hook fails CI instead of a session.

Each hook gets the same JSON a Copilot client sends: camelCase events (toolName / toolArgs,
toolArgs sometimes a JSON string) and the Claude-style form (tool_name / tool_input).
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest

ROOT = Path(__file__).resolve().parents[1]
HOOKS = ROOT / ".github" / "hooks"
SCRIPTS = HOOKS / "scripts"


def run_hook(
    name: str, payload: dict[str, Any] | str, cwd: Path = ROOT, **env: str
) -> dict[str, Any]:
    result = subprocess.run(
        [sys.executable, str(SCRIPTS / name)],
        input=payload if isinstance(payload, str) else json.dumps(payload),
        capture_output=True,
        text=True,
        cwd=cwd,
        env={**os.environ, "COPILOT_PROJECT_DIR": str(cwd), **env},
        check=False,
    )
    assert result.returncode == 0, result.stderr
    out: dict[str, Any] = json.loads(result.stdout)  # exactly one JSON object
    return out


def denied(out: dict[str, Any]) -> bool:
    return out.get("permissionDecision") == "deny"


def test_hook_config_is_valid() -> None:
    config = json.loads((HOOKS / "harness.json").read_text())
    assert config["version"] == 1
    assert set(config["hooks"]) == {"sessionStart", "preToolUse", "postToolUse", "agentStop"}
    for entries in config["hooks"].values():
        for entry in entries:
            # bash runs on Linux/macOS and in Copilot cloud agent; powershell runs on Windows.
            for shell in ("bash", "powershell"):
                script = entry[shell].split()[-1]
                assert (ROOT / script).exists(), (shell, script)
            assert entry["powershell"].split()[0] == "python", "python3 is a Store stub on Windows"


@pytest.mark.parametrize(
    ("tool", "path", "blocked"),
    [
        ("edit", "migrations/0001_init.sql", True),
        ("create", "src/taskapp/_generated/client.py", True),
        ("str_replace_editor", "uv.lock", True),
        ("edit", "src/taskapp/store.py", False),
        ("edit", str(Path(ROOT.anchor) / "outside-repo" / "migrations" / "x.sql"), False),
        ("view", "migrations/0001_init.sql", False),  # reading is fine
    ],
)
def test_protect_paths(tool: str, path: str, blocked: bool) -> None:
    out = run_hook("protect_paths.py", {"toolName": tool, "toolArgs": {"path": path}})
    assert denied(out) is blocked


def test_protect_paths_reads_json_string_args() -> None:
    args = json.dumps({"path": str(ROOT / "migrations" / "x.sql")})
    assert denied(run_hook("protect_paths.py", {"toolName": "edit", "toolArgs": args}))


def test_protect_paths_claude_style_payload() -> None:
    payload = {"tool_name": "Edit", "tool_input": {"file_path": "migrations/x.sql"}}
    assert denied(run_hook("protect_paths.py", payload))


def test_protect_paths_apply_patch() -> None:
    patch = "*** Begin Patch\n*** Update File: migrations/0002.sql\n@@\n-a\n+b\n*** End Patch"
    out = run_hook("protect_paths.py", {"toolName": "apply_patch", "toolArgs": {"input": patch}})
    assert denied(out)


@pytest.mark.parametrize(
    ("payload", "blocked"),
    [
        ({"toolName": "bash", "toolArgs": {"command": "cat .env"}}, True),
        ({"toolName": "view", "toolArgs": {"path": ".env.production"}}, True),
        ({"toolName": "bash", "toolArgs": {"command": "cat .env.example"}}, False),
        ({"toolName": "edit", "toolArgs": {"path": ".gitignore", "new_str": ".env\n"}}, False),
        ({"toolName": "bash", "toolArgs": {"command": "make check"}}, False),
    ],
)
def test_secrets_guard(payload: dict[str, Any], blocked: bool) -> None:
    assert denied(run_hook("protect_paths.py", payload)) is blocked


def test_protect_paths_tolerates_bad_input() -> None:
    assert run_hook("protect_paths.py", "not json") == {}


@pytest.mark.skipif(shutil.which("ruff") is None, reason="ruff not installed")
def test_format_on_edit_formats_python(tmp_path: Path) -> None:
    target = tmp_path / "ugly.py"
    target.write_text("x=[1,2 ,3]\n")
    out = run_hook("format_on_edit.py", {"toolName": "edit", "toolArgs": {"path": str(target)}})
    assert out == {}
    assert target.read_text() == "x = [1, 2, 3]\n"


@pytest.mark.skipif(shutil.which("ruff") is None, reason="ruff not installed")
def test_format_on_edit_reports_unfixable(tmp_path: Path) -> None:
    target = tmp_path / "bad.py"
    target.write_text("def f():\n    return undefined_name\n")
    out = run_hook("format_on_edit.py", {"toolName": "create", "toolArgs": {"path": str(target)}})
    assert "undefined_name" in out["additionalContext"]


def test_format_on_edit_ignores_other_tools() -> None:
    assert run_hook("format_on_edit.py", {"toolName": "bash", "toolArgs": {"command": "ls"}}) == {}


def git_repo(tmp_path: Path) -> Path:
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    return tmp_path


def test_quality_gate_disabled() -> None:
    assert run_hook("quality_gate.py", {}, HARNESS_STOP_GATE="0") == {}


def test_quality_gate_skips_clean_tree(tmp_path: Path) -> None:
    repo = git_repo(tmp_path)
    assert run_hook("quality_gate.py", {"sessionId": "t1"}, cwd=repo) == {}


@pytest.mark.skipif(shutil.which("ruff") is None, reason="ruff not installed")
def test_quality_gate_blocks_then_gives_up(tmp_path: Path) -> None:
    repo = git_repo(tmp_path)
    (repo / "broken.py").write_text("import os\n")  # unused import: ruff fails
    session = {"sessionId": f"gate-test-{os.getpid()}"}
    for _ in range(2):
        out = run_hook("quality_gate.py", session, cwd=repo, HARNESS_STOP_GATE_MAX="2")
        assert out["decision"] == "block"
        assert "ruff check" in out["reason"]
    assert run_hook("quality_gate.py", session, cwd=repo, HARNESS_STOP_GATE_MAX="2") == {}


def test_session_context_reports_state() -> None:
    out = run_hook("session_context.py", {"source": "startup"})
    context = out["additionalContext"]
    assert "Branch:" in context or "Working tree" in context
    assert "feature_list.json:" in context
