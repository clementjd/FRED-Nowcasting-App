"""HTTP contract. Modal's proxy authenticates every route in the deployed app."""

import logging

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from .config import MAX_BATCH, MAX_BODY_BYTES, MAX_CONTEXT, MAX_HORIZON, MIN_CONTEXT, MODEL_ID, MODEL_REVISION, QUANTILE_LEVELS, SERVICE_VERSION
from .engine import BusyError, ForecastEngine
from .schema import ForecastRequest

logger = logging.getLogger(__name__)


class LimitBody:
    """Bound streamed bodies too, rather than trusting Content-Length."""
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        size = 0
        messages = []
        while True:
            message = await receive()
            if message["type"] == "http.disconnect":
                return
            size += len(message.get("body", b""))
            if size > MAX_BODY_BYTES:
                response = JSONResponse(status_code=413, content={"detail": "Request exceeds the 1 MiB body limit."})
                return await response(scope, receive, send)
            messages.append(message)
            if not message.get("more_body", False):
                break
        index = 0

        async def replay():
            nonlocal index
            if index < len(messages):
                message = messages[index]
                index += 1
                return message
            return await receive()

        await self.app(scope, replay, send)


def create_app(engine: ForecastEngine) -> FastAPI:
    app = FastAPI(title="FRED lab · Chronos-Bolt", version=SERVICE_VERSION,
                  docs_url=None, redoc_url=None, openapi_url=None)
    app.add_middleware(LimitBody)

    @app.exception_handler(RequestValidationError)
    async def validation_error(_request: Request, error: RequestValidationError):
        # Do not echo time series values or unknown fields back in errors.
        errors = [{"loc": e["loc"], "type": e["type"]} for e in error.errors()]
        return JSONResponse(status_code=422, content={"detail": "Invalid forecast request.", "errors": errors})

    @app.get("/health")
    def health():
        return {"status": "ready", "service_version": SERVICE_VERSION,
                "model_id": MODEL_ID, "model_revision": MODEL_REVISION,
                "limits": {"min_context": MIN_CONTEXT, "max_context": MAX_CONTEXT,
                           "max_horizon": MAX_HORIZON, "max_batch": MAX_BATCH},
                "quantile_levels": list(QUANTILE_LEVELS), "supported_interval_levels": [80],
                "point_statistic": "median"}

    @app.post("/forecast")
    def forecast(body: ForecastRequest):
        try:
            return engine.forecast(body)
        except BusyError:
            return JSONResponse(status_code=429, headers={"Retry-After": "5"},
                                content={"detail": "The inference worker is busy. Retry shortly."})
        except Exception as error:
            # Only the exception type is logged; never the payload or credentials.
            logger.error("Forecast failed (%s)", type(error).__name__)
            return JSONResponse(status_code=500, content={"detail": "Forecast inference failed; no predictions were returned."})

    return app
