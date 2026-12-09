import pytest

from taskapp.models import MAX_TITLE_LENGTH, Priority, Task, TaskStatus, validate_title


def test_title_whitespace_is_normalised() -> None:
    assert validate_title("  buy   milk \n") == "buy milk"


@pytest.mark.parametrize("bad", ["", "   ", "x" * (MAX_TITLE_LENGTH + 1)])
def test_invalid_titles_are_rejected(bad: str) -> None:
    with pytest.raises(ValueError):
        validate_title(bad)


def test_tags_are_deduped_lowercased_and_sorted() -> None:
    task = Task(id=1, title="t", tags=["Work", "work", " home ", ""])
    assert task.tags == ["home", "work"]


def test_round_trip_through_dict() -> None:
    task = Task(id=7, title="ship it", priority=Priority.HIGH, status=TaskStatus.DONE, tags=["a"])
    assert Task.from_dict(task.to_dict()) == task
