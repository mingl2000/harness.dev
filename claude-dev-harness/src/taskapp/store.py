"""Persistence: a JSON-file-backed task store."""

from __future__ import annotations

import json
import os
import tempfile
from collections.abc import Iterable
from pathlib import Path

from taskapp.models import Priority, Task, TaskStatus


class TaskNotFoundError(KeyError):
    """Raised when a task id does not exist."""


class TaskStore:
    """Stores tasks in a single JSON file. Writes are atomic (temp file + rename)."""

    def __init__(self, path: str | os.PathLike[str]) -> None:
        self.path = Path(path)
        self._tasks: dict[int, Task] = {}
        self._load()

    # ---- queries ---------------------------------------------------------
    def get(self, task_id: int) -> Task:
        try:
            return self._tasks[task_id]
        except KeyError:
            raise TaskNotFoundError(task_id) from None

    def list_tasks(
        self,
        status: TaskStatus | None = None,
        tag: str | None = None,
    ) -> list[Task]:
        tasks: Iterable[Task] = self._tasks.values()
        if status is not None:
            tasks = (t for t in tasks if t.status is status)
        if tag is not None:
            wanted = tag.strip().lower()
            tasks = (t for t in tasks if wanted in t.tags)
        # Highest priority first, then oldest id first.
        return sorted(tasks, key=lambda t: (-t.priority.value, t.id))

    # ---- commands --------------------------------------------------------
    def add(
        self,
        title: str,
        priority: Priority = Priority.MEDIUM,
        tags: list[str] | None = None,
    ) -> Task:
        task = Task(id=self._next_id(), title=title, priority=priority, tags=tags or [])
        self._tasks[task.id] = task
        self._save()
        return task

    def set_status(self, task_id: int, status: TaskStatus) -> Task:
        task = self.get(task_id)
        task.status = status
        self._save()
        return task

    def delete(self, task_id: int) -> None:
        self.get(task_id)
        del self._tasks[task_id]
        self._save()

    # ---- internals -------------------------------------------------------
    def _next_id(self) -> int:
        return max(self._tasks, default=0) + 1

    def _load(self) -> None:
        if not self.path.exists():
            return
        raw = json.loads(self.path.read_text(encoding="utf-8") or "[]")
        self._tasks = {t.id: t for t in (Task.from_dict(item) for item in raw)}

    def _save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = json.dumps([t.to_dict() for t in self._tasks.values()], indent=2)
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=".tasks-", suffix=".json")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(payload)
            os.replace(tmp, self.path)
        except BaseException:
            Path(tmp).unlink(missing_ok=True)
            raise
