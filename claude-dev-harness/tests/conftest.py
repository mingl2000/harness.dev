from pathlib import Path

import pytest

from taskapp import TaskStore


@pytest.fixture
def db_path(tmp_path: Path) -> Path:
    return tmp_path / "tasks.json"


@pytest.fixture
def store(db_path: Path) -> TaskStore:
    return TaskStore(db_path)
