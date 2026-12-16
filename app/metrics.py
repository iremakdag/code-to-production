"""Prometheus metrics for the Task API.

Each app instance gets its own registry, so tests can create several apps
without "Duplicated timeseries" errors.
"""

import time

from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import Response
from starlette.routing import Match


class Metrics:
    def __init__(self, version: str) -> None:
        self.registry = CollectorRegistry()
        self.requests = Counter(
            "http_requests_total",
            "HTTP requests by method, route template and status code",
            ["method", "path", "status"],
            registry=self.registry,
        )
        self.latency = Histogram(
            "http_request_duration_seconds",
            "HTTP request latency in seconds",
            ["method", "path"],
            buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5),
            registry=self.registry,
        )
        self.tasks_created = Counter(
            "taskapi_tasks_created", "Tasks created since start", registry=self.registry
        )
        self.tasks_open = Gauge("taskapi_tasks_open", "Tasks not yet done", registry=self.registry)
        build_info = Gauge(
            "taskapi_build_info",
            "Build information; the value is always 1",
            ["version"],
            registry=self.registry,
        )
        build_info.labels(version=version).set(1)

    def render(self) -> Response:
        return Response(generate_latest(self.registry), media_type=CONTENT_TYPE_LATEST)


def route_template(request: Request) -> str:
    """Return the matched route path (e.g. /api/tasks/{task_id}) to keep label cardinality low."""
    for route in request.app.routes:
        match, _ = route.matches(request.scope)
        if match == Match.FULL:
            return route.path
    return "unmatched"


class MetricsMiddleware(BaseHTTPMiddleware):
    def __init__(self, app, metrics: Metrics) -> None:
        super().__init__(app)
        self.metrics = metrics

    async def dispatch(self, request: Request, call_next):
        path = route_template(request)
        if path == "/metrics":
            return await call_next(request)
        start = time.perf_counter()
        status = 500
        try:
            response = await call_next(request)
            status = response.status_code
            return response
        finally:
            self.metrics.latency.labels(request.method, path).observe(time.perf_counter() - start)
            self.metrics.requests.labels(request.method, path, str(status)).inc()
