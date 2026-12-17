from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, HTTPException, Path
from pydantic import BaseModel, ConfigDict, Field, field_validator
from prometheus_fastapi_instrumentator import Instrumentator
from sqlalchemy.orm import Session

from database import Base, engine, get_db
from models import Task


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(bind=engine)
    yield


app = FastAPI(title="Task API", lifespan=lifespan)
Instrumentator().instrument(app).expose(app)


@app.middleware("http")
async def add_security_headers(request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Cross-Origin-Resource-Policy"] = "same-origin"
    return response


class TaskIn(BaseModel):
    title: str = Field(min_length=1, max_length=255)
    done: bool = False

    @field_validator("title")
    @classmethod
    def reject_null_bytes(cls, value: str) -> str:
        if "\x00" in value:
            raise ValueError("Title must not contain null bytes")
        return value


class TaskOut(TaskIn):
    model_config = ConfigDict(from_attributes=True)

    id: int


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/tasks", response_model=list[TaskOut])
def list_tasks(db: Session = Depends(get_db)):
    return db.query(Task).order_by(Task.id).all()


@app.post("/tasks", response_model=TaskOut, status_code=201)
def create_task(task: TaskIn, db: Session = Depends(get_db)):
    db_task = Task(**task.model_dump())
    db.add(db_task)
    db.commit()
    db.refresh(db_task)
    return db_task


@app.get("/tasks/{task_id}", response_model=TaskOut)
def get_task(task_id: int = Path(ge=1, le=2_147_483_647), db: Session = Depends(get_db)):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(404, "Task not found")
    return task


@app.put("/tasks/{task_id}", response_model=TaskOut)
def update_task(task: TaskIn, task_id: int = Path(ge=1, le=2_147_483_647), db: Session = Depends(get_db)):
    db_task = db.get(Task, task_id)
    if db_task is None:
        raise HTTPException(404, "Task not found")

    for key, value in task.model_dump().items():
        setattr(db_task, key, value)

    db.commit()
    db.refresh(db_task)
    return db_task


@app.delete("/tasks/{task_id}", status_code=204)
def delete_task(task_id: int = Path(ge=1, le=2_147_483_647), db: Session = Depends(get_db)):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(404, "Task not found")

    db.delete(task)
    db.commit()
