"""Task CRUD and validation tests."""

import uuid

from fastapi.testclient import TestClient

TASK_PAYLOAD = {
    "title": "Write CI pipeline",
    "description": "Lint, test, build, scan",
    "status": "in-progress",
}


def test_create_task_returns_camel_case_payload(client: TestClient) -> None:
    response = client.post("/api/tasks", json=TASK_PAYLOAD)

    assert response.status_code == 201
    body = response.json()
    assert body["title"] == "Write CI pipeline"
    assert body["status"] == "in-progress"
    assert body["createdAt"]
    assert body["updatedAt"]
    uuid.UUID(body["id"])


def test_create_task_defaults_to_todo_and_optional_description(client: TestClient) -> None:
    response = client.post("/api/tasks", json={"title": "  Ship it  "})

    assert response.status_code == 201
    body = response.json()
    assert body["title"] == "Ship it"
    assert body["description"] is None
    assert body["status"] == "todo"


def test_list_get_update_and_delete_task(client: TestClient) -> None:
    created = client.post("/api/tasks", json=TASK_PAYLOAD).json()
    task_id = created["id"]

    listed = client.get("/api/tasks")
    assert listed.status_code == 200
    assert [task["id"] for task in listed.json()] == [task_id]

    fetched = client.get(f"/api/tasks/{task_id}")
    assert fetched.status_code == 200
    assert fetched.json()["title"] == "Write CI pipeline"

    updated = client.patch(f"/api/tasks/{task_id}", json={"status": "done"})
    assert updated.status_code == 200
    assert updated.json()["status"] == "done"
    assert updated.json()["title"] == "Write CI pipeline"

    cleared = client.patch(f"/api/tasks/{task_id}", json={"description": None})
    assert cleared.status_code == 200
    assert cleared.json()["description"] is None

    deleted = client.delete(f"/api/tasks/{task_id}")
    assert deleted.status_code == 204
    assert deleted.content == b""

    missing = client.get(f"/api/tasks/{task_id}")
    assert missing.status_code == 404
    assert missing.json()["detail"] == "Task not found"


def test_unknown_task_returns_404(client: TestClient) -> None:
    unknown = uuid.uuid4()
    assert client.get(f"/api/tasks/{unknown}").status_code == 404
    assert client.patch(f"/api/tasks/{unknown}", json={"status": "done"}).status_code == 404
    assert client.delete(f"/api/tasks/{unknown}").status_code == 404


def test_invalid_task_id_returns_422(client: TestClient) -> None:
    assert client.get("/api/tasks/not-a-uuid").status_code == 422


def test_title_is_required_and_not_blank(client: TestClient) -> None:
    assert client.post("/api/tasks", json={}).status_code == 422
    assert client.post("/api/tasks", json={"title": "   "}).status_code == 422
    assert client.post("/api/tasks", json={"title": "x" * 201}).status_code == 422


def test_invalid_status_is_rejected(client: TestClient) -> None:
    response = client.post("/api/tasks", json={"title": "Task", "status": "blocked"})
    assert response.status_code == 422


def test_patch_rejects_null_required_fields(client: TestClient) -> None:
    created = client.post("/api/tasks", json={"title": "Task"}).json()
    task_id = created["id"]

    assert client.patch(f"/api/tasks/{task_id}", json={"title": None}).status_code == 422
    assert client.patch(f"/api/tasks/{task_id}", json={"status": None}).status_code == 422


def test_patch_with_empty_body_is_a_noop(client: TestClient) -> None:
    created = client.post("/api/tasks", json={"title": "Task"}).json()
    response = client.patch(f"/api/tasks/{created['id']}", json={})

    assert response.status_code == 200
    assert response.json()["title"] == "Task"
    assert response.json()["status"] == "todo"
