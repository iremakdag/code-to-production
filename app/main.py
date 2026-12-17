"""Task API: a small REST service used to demonstrate packaging, deployment and observability."""

import os

from fastapi import FastAPI, HTTPException, Response
from pydantic import BaseModel, Field, field_validator

from app.metrics import Metrics, MetricsMiddleware
from app.store import TaskStore


class TaskIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)

    @field_validator("title")
    @classmethod
    def not_blank(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("title must not be blank")
        return value


class TaskUpdate(BaseModel):
    done: bool


def create_app() -> FastAPI:
    version = os.getenv("GIT_SHA", "dev")
    app = FastAPI(title="Task API v2", version=version)
    store = TaskStore()
    metrics = Metrics(version)
    app.add_middleware(MetricsMiddleware, metrics=metrics)

    def sync_gauge() -> None:
        metrics.tasks_open.set(store.open_count())

    def get_or_404(task_id: int):
        task = store.get(task_id)
        if task is None:
            raise HTTPException(status_code=404, detail="task not found")
        return task

    @app.get("/health")
    def health():
        return {"status": "ok"}

    @app.get("/version")
    def get_version():
        return {"version": version}

    @app.get("/debug/error", include_in_schema=False)
    def debug_error():
        """Always fails. Used in the demo to trigger the TaskApiHighErrorRate alert on purpose."""
        raise HTTPException(status_code=500, detail="intentional error for alert demo")

    @app.get("/metrics", include_in_schema=False)
    def get_metrics():
        return metrics.render()

    @app.get("/api/tasks")
    def list_tasks():
        return [t.to_dict() for t in store.list()]

    @app.post("/api/tasks", status_code=201)
    def create_task(body: TaskIn):
        task = store.add(body.title)
        metrics.tasks_created.inc()
        sync_gauge()
        return task.to_dict()

    @app.get("/api/tasks/{task_id}")
    def get_task(task_id: int):
        return get_or_404(task_id).to_dict()

    @app.patch("/api/tasks/{task_id}")
    def update_task(task_id: int, body: TaskUpdate):
        get_or_404(task_id)
        task = store.set_done(task_id, body.done)
        sync_gauge()
        return task.to_dict()

    @app.delete("/api/tasks/{task_id}", status_code=204)
    def delete_task(task_id: int):
        if not store.delete(task_id):
            raise HTTPException(status_code=404, detail="task not found")
        sync_gauge()
        return Response(status_code=204)

    return app


app = create_app()
