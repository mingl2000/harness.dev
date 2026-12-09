from pathlib import Path

import pytest

from taskapp import Priority, TaskNotFoundError, TaskStatus, TaskStore


def test_add_assigns_incrementing_ids(store: TaskStore) -> None:
    assert store.add("a").id == 1
    assert store.add("b").id == 2


def test_tasks_persist_across_instances(db_path: Path) -> None:
    TaskStore(db_path).add("persist me", Priority.HIGH, ["x"])
    reloaded = TaskStore(db_path).get(1)
    assert reloaded.title == "persist me"
    assert reloaded.priority is Priority.HIGH


def test_list_sorts_by_priority_then_id(store: TaskStore) -> None:
    store.add("low", Priority.LOW)
    store.add("high", Priority.HIGH)
    store.add("high2", Priority.HIGH)
    assert [t.title for t in store.list_tasks()] == ["high", "high2", "low"]


def test_list_filters_by_status_and_tag(store: TaskStore) -> None:
    store.add("a", tags=["work"])
    store.add("b", tags=["home"])
    store.set_status(1, TaskStatus.DONE)
    assert [t.title for t in store.list_tasks(status=TaskStatus.DONE)] == ["a"]
    assert [t.title for t in store.list_tasks(tag="HOME")] == ["b"]


def test_delete_then_get_raises(store: TaskStore) -> None:
    store.add("gone")
    store.delete(1)
    with pytest.raises(TaskNotFoundError):
        store.get(1)


def test_unknown_id_raises(store: TaskStore) -> None:
    with pytest.raises(TaskNotFoundError):
        store.set_status(99, TaskStatus.DONE)


def test_no_temp_files_left_behind(store: TaskStore, db_path: Path) -> None:
    store.add("a")
    assert [p.name for p in db_path.parent.iterdir()] == ["tasks.json"]
