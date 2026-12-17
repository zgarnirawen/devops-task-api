from contextlib import asynccontextmanager
import time
import uuid

from fastapi import Depends, FastAPI, HTTPException, Path
from pydantic import BaseModel, ConfigDict, Field, field_validator
from prometheus_fastapi_instrumentator import Instrumentator
from sqlalchemy.orm import Session

from database import Base, engine, get_db
from logging_config import logger
from models import Task
from tracing import configure_tracing, shutdown_tracing


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(bind=engine)
    try:
        yield
    finally:
        shutdown_tracing(app.state.tracer_provider)

app = FastAPI(title="Task API", lifespan=lifespan)

app.state.tracer_provider = configure_tracing(app)

Instrumentator(excluded_handlers=["/metrics"]).instrument(app).expose(app)


@app.middleware("http")
async def add_security_headers(request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Cross-Origin-Resource-Policy"] = "same-origin"
    return response


class RequestLoggingMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        request_id = str(uuid.uuid4())
        scope.setdefault("state", {})["request_id"] = request_id

        start_time = time.perf_counter()
        status_code = 500

        async def send_with_request_id(message):
            nonlocal status_code

            if message["type"] == "http.response.start":
                status_code = message["status"]
                headers = list(message.get("headers", []))
                headers.append(
                    (b"x-request-id", request_id.encode("ascii"))
                )
                message["headers"] = headers

            await send(message)

        try:
            await self.app(scope, receive, send_with_request_id)
        except Exception:
            duration_ms = round(
                (time.perf_counter() - start_time) * 1000, 2
            )

            logger.exception(
                "HTTP request failed",
                extra={
                    "method": scope["method"],
                    "path": scope["path"],
                    "status": status_code,
                    "duration_ms": duration_ms,
                    "request_id": request_id,
                },
            )
            raise
        else:
            duration_ms = round(
                (time.perf_counter() - start_time) * 1000, 2
            )

            log_method = (
                logger.error if status_code >= 500
                else logger.warning if status_code >= 400
                else logger.info
            )

            log_method(
                "HTTP request completed",
                extra={
                    "method": scope["method"],
                    "path": scope["path"],
                    "status": status_code,
                    "duration_ms": duration_ms,
                    "request_id": request_id,
                },
            )


app.add_middleware(RequestLoggingMiddleware)


@app.exception_handler(Exception)
async def unhandled_exception_handler(request, exc):
    from fastapi.responses import JSONResponse

    request_id = request.scope.get("state", {}).get("request_id", "")

    return JSONResponse(
        status_code=500,
        content={"detail": "Internal Server Error"},
        headers={
            "X-Request-ID": request_id,
            "X-Content-Type-Options": "nosniff",
            "Cross-Origin-Resource-Policy": "same-origin",
        },
    )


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
