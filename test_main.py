import pytest
from fastapi.testclient import TestClient

from database import SessionLocal
from main import app
from models import Task


@pytest.fixture
def client():
    with TestClient(app) as test_client:
        with SessionLocal() as db:
            db.query(Task).delete()
            db.commit()

        yield test_client

        with SessionLocal() as db:
            db.query(Task).delete()
            db.commit()


def test_health(client):
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.headers["cross-origin-resource-policy"] == "same-origin"


def test_create_and_get_task(client):
    response = client.post(
        "/tasks",
        json={"title": "write tests", "done": False},
    )

    assert response.status_code == 201
    created_task = response.json()
    assert created_task["title"] == "write tests"
    assert created_task["done"] is False
    assert "id" in created_task

    task_id = created_task["id"]
    response = client.get(f"/tasks/{task_id}")

    assert response.status_code == 200
    assert response.json() == created_task


def test_update_task(client):
    created = client.post(
        "/tasks",
        json={"title": "original title"},
    )
    task_id = created.json()["id"]

    response = client.put(
        f"/tasks/{task_id}",
        json={"title": "updated title", "done": True},
    )

    assert response.status_code == 200
    assert response.json()["title"] == "updated title"
    assert response.json()["done"] is True


def test_get_missing_task(client):
    response = client.get("/tasks/999999999")

    assert response.status_code == 404


def test_delete_task(client):
    created = client.post(
        "/tasks",
        json={"title": "temporary task"},
    )
    task_id = created.json()["id"]

    response = client.delete(f"/tasks/{task_id}")
    assert response.status_code == 204

    response = client.get(f"/tasks/{task_id}")
    assert response.status_code == 404


@pytest.mark.parametrize("title", ["", "x" * 256])
def test_rejects_invalid_task_titles(client, title):
    response = client.post(
        "/tasks",
        json={"title": title},
    )

    assert response.status_code == 422


@pytest.mark.parametrize("title", ["\\x00", "valid\\x00title"])
def test_rejects_null_bytes_in_task_titles(client, title):
    response = client.post(
        "/tasks",
        json={"title": title},
    )

    assert response.status_code == 422
    assert response.json()["detail"][0]["loc"] == ["body", "title"]

    with SessionLocal() as db:
        assert db.query(Task).count() == 0


@pytest.mark.parametrize(
    "task_id",
    [-1, 0, 2147483648, 8257560107428643163],
)
def test_rejects_out_of_range_task_ids(client, task_id):
    url = f"/tasks/{task_id}"

    get_response = client.get(url)
    put_response = client.put(url, json={"title": "valid task"})
    delete_response = client.delete(url)

    assert get_response.status_code == 422
    assert put_response.status_code == 422
    assert delete_response.status_code == 422
