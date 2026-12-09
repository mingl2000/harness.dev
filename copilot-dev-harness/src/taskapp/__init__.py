"""taskapp: a tiny task tracker used to demonstrate the Claude dev harness.

Replace this package with your own code. It exists so that the hooks, tests, lint,
CI and Copilot review have something real to work on from the first clone.
"""

from taskapp.models import Priority, Task, TaskStatus
from taskapp.store import TaskNotFoundError, TaskStore

__all__ = ["Priority", "Task", "TaskNotFoundError", "TaskStatus", "TaskStore"]
__version__ = "0.1.0"
