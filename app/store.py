"""In-memory task store. Intentionally simple: the assignment is about the pipeline, not persistence."""

from dataclasses import asdict, dataclass
from threading import Lock


@dataclass
class Task:
    id: int
    title: str
    done: bool = False

    def to_dict(self) -> dict:
        return asdict(self)


class TaskStore:
    def __init__(self) -> None:
        self._tasks: dict[int, Task] = {}
        self._next_id = 1
        self._lock = Lock()

    def list(self) -> list[Task]:
        return list(self._tasks.values())

    def get(self, task_id: int) -> Task | None:
        return self._tasks.get(task_id)

    def add(self, title: str) -> Task:
        with self._lock:
            task = Task(id=self._next_id, title=title)
            self._tasks[task.id] = task
            self._next_id += 1
            return task

    def set_done(self, task_id: int, done: bool) -> Task | None:
        task = self._tasks.get(task_id)
        if task is not None:
            task.done = done
        return task

    def delete(self, task_id: int) -> bool:
        with self._lock:
            return self._tasks.pop(task_id, None) is not None

    def open_count(self) -> int:
        return sum(1 for t in self._tasks.values() if not t.done)
