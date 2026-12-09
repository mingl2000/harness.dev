from pathlib import Path

import pytest

from taskapp.cli import main


def run(db: Path, *args: str) -> int:
    return main(["--db", str(db), *args])


def test_add_and_list(db_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    assert run(db_path, "add", "write docs", "-p", "high", "-t", "docs") == 0
    assert run(db_path, "list") == 0
    out = capsys.readouterr().out
    assert "(high) write docs  #docs" in out


def test_done_marks_task(db_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    run(db_path, "add", "x")
    assert run(db_path, "done", "1") == 0
    assert "[x]" in capsys.readouterr().out.splitlines()[-1]


def test_missing_id_exits_1(db_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    assert run(db_path, "rm", "42") == 1
    assert "no task with id 42" in capsys.readouterr().err


def test_empty_title_exits_2(db_path: Path) -> None:
    assert run(db_path, "add", "   ") == 2
