"""Common request handling with a replaceable inference backend for contract tests."""

import hashlib
import json
import threading
import time
import uuid
from typing import Protocol

import numpy as np

from .config import MODEL_ID, MODEL_REVISION, QUANTILE_LEVELS, SERVICE_VERSION
from .schema import ForecastRequest


class Backend(Protocol):
    def predict(self, series: list[list[float]], horizon: int) -> np.ndarray:
        """Return shape [series, quantile, horizon] in original units."""


class BusyError(Exception):
    pass


class InvalidPredictionError(Exception):
    pass


class ForecastEngine:
    def __init__(self, backend: Backend, runtime: dict | None = None):
        self.backend = backend
        self.runtime = runtime or {}
        self._lock = threading.Lock()

    def forecast(self, request: ForecastRequest) -> dict:
        if not self._lock.acquire(blocking=False):
            raise BusyError("The inference worker is busy. Retry shortly.")
        started = time.perf_counter()
        try:
            values = [s.values for s in request.series]
            raw = np.asarray(self.backend.predict(values, request.horizon), dtype=np.float64)
            expected = (len(values), len(QUANTILE_LEVELS), request.horizon)
            if raw.shape != expected or not np.isfinite(raw).all():
                raise InvalidPredictionError("The model returned invalid predictions.")
            # Quantile regression can cross. Rearrangement is explicit and reported,
            # and never extrapolates beyond the model's native probability levels.
            crossed = np.any(np.diff(raw, axis=1) < 0, axis=1)
            ordered = np.sort(raw, axis=1)
            results = []
            for i, item in enumerate(request.series):
                item_hash = hashlib.sha256(json.dumps(item.values, separators=(",", ":"), allow_nan=False).encode()).hexdigest()
                results.append({
                    "id": item.id,
                    "context_length": len(item.values),
                    "values_sha256": item_hash,
                    "steps": list(range(1, request.horizon + 1)),
                    "point": ordered[i, 4, :].tolist(),
                    "point_statistic": "median",
                    "quantiles": {f"{q:.1f}": ordered[i, j, :].tolist() for j, q in enumerate(QUANTILE_LEVELS)},
                    "intervals": {"80": {"lower": ordered[i, 0, :].tolist(), "upper": ordered[i, 8, :].tolist()}},
                    "rearranged_steps": int(crossed[i].sum()),
                })
            canonical = json.dumps(request.model_dump(), sort_keys=True, separators=(",", ":"), allow_nan=False)
            return {
                "schema_version": 1,
                "service_version": SERVICE_VERSION,
                "request_id": str(uuid.uuid4()),
                "input_sha256": hashlib.sha256(canonical.encode()).hexdigest(),
                "model_id": MODEL_ID,
                "model_revision": MODEL_REVISION,
                "horizon": request.horizon,
                "quantile_levels": list(QUANTILE_LEVELS),
                "supported_interval_levels": [80],
                "postprocessing": "Quantiles sorted within each forecast step if they cross; no tail extrapolation.",
                "runtime": self.runtime,
                "inference_seconds": round(time.perf_counter() - started, 6),
                "results": results,
            }
        finally:
            self._lock.release()
