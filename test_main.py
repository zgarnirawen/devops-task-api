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
