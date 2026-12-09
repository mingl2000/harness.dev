"""Command-line interface: `taskapp add|list|start|done|rm`."""

from __future__ import annotations

import argparse
import os
import sys
from collections.abc import Sequence

from taskapp.models import Priority, Task, TaskStatus
from taskapp.store import TaskNotFoundError, TaskStore

DEFAULT_DB = os.environ.get("TASKAPP_DB", "tasks.json")


def _format(task: Task) -> str:
    mark = {"todo": "[ ]", "in_progress": "[~]", "done": "[x]"}[task.status.value]
    tags = f"  #{' #'.join(task.tags)}" if task.tags else ""
    return f"{task.id:>3} {mark} ({task.priority.name.lower()}) {task.title}{tags}"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="taskapp", description="Tiny task tracker")
    parser.add_argument("--db", default=DEFAULT_DB, help="path to the JSON task file")
    sub = parser.add_subparsers(dest="command", required=True)

    add = sub.add_parser("add", help="add a task")
    add.add_argument("title")
    add.add_argument("-p", "--priority", choices=[p.name.lower() for p in Priority])
    add.add_argument("-t", "--tag", action="append", default=[])

    ls = sub.add_parser("list", help="list tasks")
    ls.add_argument("-s", "--status", choices=[s.value for s in TaskStatus])
    ls.add_argument("-t", "--tag")

    for name in ("start", "done", "rm"):
        cmd = sub.add_parser(name)
        cmd.add_argument("id", type=int)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    store = TaskStore(args.db)
    try:
        if args.command == "add":
            prio = Priority[args.priority.upper()] if args.priority else Priority.MEDIUM
            print(_format(store.add(args.title, prio, args.tag)))
        elif args.command == "list":
            status = TaskStatus(args.status) if args.status else None
            for task in store.list_tasks(status=status, tag=args.tag):
                print(_format(task))
        elif args.command == "start":
            print(_format(store.set_status(args.id, TaskStatus.IN_PROGRESS)))
        elif args.command == "done":
            print(_format(store.set_status(args.id, TaskStatus.DONE)))
        elif args.command == "rm":
            store.delete(args.id)
            print(f"deleted {args.id}")
    except TaskNotFoundError as exc:
        print(f"error: no task with id {exc.args[0]}", file=sys.stderr)
        return 1
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
