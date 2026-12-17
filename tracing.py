import os

from fastapi import FastAPI
from database import engine
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import (
    OTLPSpanExporter,
)
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.instrumentation.sqlalchemy import SQLAlchemyInstrumentor
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor


def configure_tracing(app: FastAPI) -> TracerProvider:
    """Configure distributed tracing and export spans through OTLP."""

    resource = Resource.create(
        {
            "service.name": "task-api",
            "service.version": "1.0.0",
        }
    )

    provider = TracerProvider(resource=resource)

    endpoint = os.getenv(
        "OTEL_EXPORTER_OTLP_ENDPOINT",
        "http://localhost:4317",
    )

    exporter = OTLPSpanExporter(
        endpoint=endpoint,
        insecure=True,
    )

    provider.add_span_processor(BatchSpanProcessor(exporter))

    SQLAlchemyInstrumentor().instrument(
        engine=engine,
        tracer_provider=provider,
    )

    FastAPIInstrumentor.instrument_app(
        app,
        tracer_provider=provider,
        excluded_urls=r".*/(health|metrics)(\?.*)?$",
    )

    return provider


def shutdown_tracing(provider: TracerProvider) -> None:
    """Flush pending spans and shut down the tracing provider."""

    provider.force_flush(timeout_millis=5000)
    provider.shutdown()
