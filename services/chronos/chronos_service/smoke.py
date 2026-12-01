"""Real-model checks, runnable locally or inside a Modal CPU container."""

import argparse
import json
import math
from pathlib import Path

from .config import MODEL_REVISION
from .engine import ForecastEngine
from .schema import ForecastRequest


def example_request() -> dict:
    return {"series": [
        {"id": "monthly-demo", "values": [100 + i * 0.3 + 5 * math.sin(2 * math.pi * i / 12) for i in range(96)]},
        {"id": "quarterly-demo", "values": [200 + i * 0.5 + 3 * math.sin(2 * math.pi * i / 4) for i in range(48)]},
    ], "horizon": 12}


def check_engine(engine: ForecastEngine) -> dict:
    request = ForecastRequest.model_validate(example_request())
    first = engine.forecast(request)
    second = engine.forecast(request)
    assert first["results"] == second["results"], "Predictions changed across identical CPU requests."
    assert first["input_sha256"] == second["input_sha256"]
    for result in first["results"]:
        assert len(result["point"]) == 12
        assert result["point"] == result["quantiles"]["0.5"]
        assert set(result["intervals"]) == {"80"}
        assert result["context_length"] in (48, 96)
    return {"status": "passed", "model_id": first["model_id"], "model_revision": first["model_revision"],
            "batch_size": 2, "horizon": 12, "repeatable": True,
            "first_inference_seconds": first["inference_seconds"], "second_inference_seconds": second["inference_seconds"],
            "runtime": first["runtime"],
            "rearranged_steps": [r["rearranged_steps"] for r in first["results"]]}


def main():
    from .backend import ChronosBackend, download_model

    parser = argparse.ArgumentParser(description="Smoke-test the actual pinned Chronos-Bolt checkpoint on CPU.")
    parser.add_argument("--download", action="store_true", help="Fetch the public checkpoint into the local cache first.")
    parser.add_argument("--model-root", type=Path, default=Path(__file__).resolve().parent.parent / ".model-cache")
    args = parser.parse_args()
    directory = download_model(args.model_root) if args.download else args.model_root / MODEL_REVISION
    backend = ChronosBackend(directory)
    print(json.dumps(check_engine(ForecastEngine(backend, runtime=backend.runtime())), indent=2))


if __name__ == "__main__":
    main()
