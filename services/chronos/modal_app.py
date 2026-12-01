"""Deploy from this directory: uv run modal deploy modal_app.py."""

import json
from pathlib import Path

import modal

from chronos_service.config import MODEL_ID, MODEL_REVISION

ROOT = Path(__file__).resolve().parent
MODEL_ROOT = "/models"
app = modal.App("fred-chronos-bolt")
weights = modal.Volume.from_name("fred-chronos-bolt-weights", create_if_missing=True)

image = (
    modal.Image.debian_slim(python_version="3.12")
    .pip_install_from_requirements(str(ROOT / "requirements-modal.lock"))
    .env({"HF_HUB_DISABLE_TELEMETRY": "1", "TOKENIZERS_PARALLELISM": "false"})
    .add_local_python_source("chronos_service")
)


@app.function(image=image, volumes={MODEL_ROOT: weights}, cpu=1, memory=1024,
              timeout=600, max_containers=1)
def download_model():
    """One-time model staging. Re-running verifies/reuses the pinned snapshot."""
    from chronos_service.backend import download_model as download

    path = download(MODEL_ROOT)
    weights.commit()
    return {"model_id": MODEL_ID, "revision": MODEL_REVISION, "path": str(path), "verified": True}


@app.cls(image=image, volumes={MODEL_ROOT: weights}, cpu=2, memory=4096,
         min_containers=0, max_containers=1, scaledown_window=60, timeout=120)
class Forecaster:
    @modal.enter()
    def load(self):
        from chronos_service.backend import ChronosBackend
        from chronos_service.engine import ForecastEngine

        directory = Path(MODEL_ROOT) / MODEL_REVISION
        if not (directory / "snapshot.json").is_file():
            raise RuntimeError("Stage weights first: modal run modal_app.py::download_model")
        backend = ChronosBackend(directory)
        self.engine = ForecastEngine(backend, runtime=backend.runtime())

    @modal.asgi_app(requires_proxy_auth=True)
    def web(self):
        from chronos_service.api import create_app
        return create_app(self.engine)

    @modal.method()
    def verify(self):
        from chronos_service.smoke import check_engine
        return check_engine(self.engine)


@app.local_entrypoint()
def smoke():
    """Run real inference in Modal without needing an HTTP Proxy Token yet."""
    print(json.dumps(Forecaster().verify.remote(), indent=2))
