import pytest
from fastapi.testclient import TestClient

from app.main import create_app


@pytest.fixture()
def client():
    return TestClient(create_app())


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json() == {"status": "ok"}


def test_version_defaults_to_dev(client, monkeypatch):
    monkeypatch.delenv("GIT_SHA", raising=False)
    r = client.get("/version")
    assert r.status_code == 200
    assert r.json()["version"] == "dev"


def test_version_reads_git_sha(monkeypatch):
    monkeypatch.setenv("GIT_SHA", "abc1234")
    r = TestClient(create_app()).get("/version")
    assert r.json()["version"] == "abc1234"


def test_create_and_list_tasks(client):
    r = client.post("/api/tasks", json={"title": "Write report"})
    assert r.status_code == 201
    task = r.json()
    assert task["title"] == "Write report"
    assert task["done"] is False
    assert client.get("/api/tasks").json() == [task]


def test_get_complete_and_delete_task(client):
    task_id = client.post("/api/tasks", json={"title": "Deploy"}).json()["id"]
    assert client.get(f"/api/tasks/{task_id}").status_code == 200

    r = client.patch(f"/api/tasks/{task_id}", json={"done": True})
    assert r.status_code == 200
    assert r.json()["done"] is True

    assert client.delete(f"/api/tasks/{task_id}").status_code == 204
    assert client.get(f"/api/tasks/{task_id}").status_code == 404


@pytest.mark.parametrize("payload", [{}, {"title": ""}, {"title": "   "}, {"title": "x" * 201}])
def test_invalid_title_is_rejected(client, payload):
    assert client.post("/api/tasks", json=payload).status_code == 422


def test_unknown_task_returns_404(client):
    assert client.get("/api/tasks/999").status_code == 404
    assert client.patch("/api/tasks/999", json={"done": True}).status_code == 404
    assert client.delete("/api/tasks/999").status_code == 404


def test_metrics_exposed_with_route_template(client):
    client.post("/api/tasks", json={"title": "a"})
    client.get("/api/tasks/1")
    client.get("/api/tasks/42")
    body = client.get("/metrics").text
    assert "taskapi_tasks_created_total" in body
    assert "taskapi_build_info" in body
    assert 'path="/api/tasks/{task_id}"' in body
    assert 'path="/api/tasks/42"' not in body


def test_debug_error_is_counted_as_5xx(client):
    assert client.get("/debug/error").status_code == 500
    body = client.get("/metrics").text
    assert 'http_requests_total{method="GET",path="/debug/error",status="500"} 1.0' in body


def test_unmatched_paths_are_grouped(client):
    client.get("/does-not-exist-123")
    body = client.get("/metrics").text
    assert 'path="unmatched"' in body
    assert "does-not-exist-123" not in body
