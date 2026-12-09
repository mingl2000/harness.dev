"""Tests for harness/review.py that don't call the API."""

from __future__ import annotations

import io

import pytest

from harness import models, review


def test_model_ids_are_current_generation() -> None:
    assert models.OPUS == "claude-opus-5-5"
    assert models.SONNET == "claude-sonnet-5-5"
    assert models.HAIKU == "claude-haiku-5-5"


def test_user_message_wraps_diff_and_conventions() -> None:
    msg = review.build_user_message("+added line", "use make check")
    assert "<diff>\n+added line\n</diff>" in msg
    assert "<conventions>\nuse make check\n</conventions>" in msg


def test_empty_diff_short_circuits(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("sys.stdin", io.StringIO(""))
    assert review.main(["--stdin"]) == 0


def test_oversized_diff_is_rejected(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("sys.stdin", io.StringIO("x" * (review.MAX_DIFF_CHARS + 1)))
    assert review.main(["--stdin"]) == 2


def test_blocking_verdict_sets_exit_code(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("sys.stdin", io.StringIO("+bug"))
    monkeypatch.setattr(
        review, "review", lambda d, c: f"## Blocking issues\n...\n{review.BLOCKING_MARKER}"
    )
    assert review.main(["--stdin"]) == 1
