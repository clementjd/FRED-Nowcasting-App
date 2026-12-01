"""CPU inference with a pinned, locally verified Hugging Face snapshot."""

import hashlib
import importlib.metadata
import json
import platform
from pathlib import Path

from .config import CONFIG_SHA256, MAX_CONTEXT, MAX_HORIZON, MODEL_ID, MODEL_REVISION, QUANTILE_LEVELS, WEIGHTS_SHA256


def verify_files(target: Path):
    for name, expected in (("config.json", CONFIG_SHA256), ("model.safetensors", WEIGHTS_SHA256)):
        with (target / name).open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").hexdigest()
        if actual != expected:
            raise RuntimeError(f"The cached {name} failed its pinned SHA-256 check.")


def download_model(root: str | Path) -> Path:
    from huggingface_hub import snapshot_download

    target = Path(root) / MODEL_REVISION
    snapshot_download(
        repo_id=MODEL_ID,
        revision=MODEL_REVISION,
        local_dir=str(target),
        allow_patterns=["config.json", "model.safetensors"],
    )
    for name in ("config.json", "model.safetensors"):
        if not (target / name).is_file():
            raise RuntimeError(f"The model snapshot is missing {name}.")
    verify_files(target)
    (target / "snapshot.json").write_text(json.dumps({"model_id": MODEL_ID, "revision": MODEL_REVISION}))
    return target


class ChronosBackend:
    def __init__(self, model_dir: str | Path):
        import torch
        from chronos import ChronosBoltPipeline

        model_dir = Path(model_dir)
        manifest = json.loads((model_dir / "snapshot.json").read_text())
        if manifest != {"model_id": MODEL_ID, "revision": MODEL_REVISION}:
            raise RuntimeError("The cached snapshot does not match the configured model revision.")
        verify_files(model_dir)
        torch.set_num_threads(2)
        if torch.get_num_interop_threads() != 1:
            torch.set_num_interop_threads(1)
        torch.manual_seed(2026)
        torch.use_deterministic_algorithms(True)
        self.torch = torch
        self.pipeline = ChronosBoltPipeline.from_pretrained(
            str(model_dir), device_map="cpu", dtype=torch.float32, local_files_only=True,
        )
        self.pipeline.model.eval()
        if self.pipeline.model_context_length != MAX_CONTEXT or self.pipeline.model_prediction_length != MAX_HORIZON:
            raise RuntimeError("The checkpoint's context/horizon limits differ from the service contract.")
        if tuple(self.pipeline.quantiles) != QUANTILE_LEVELS:
            raise RuntimeError("The checkpoint's native quantiles differ from the service contract.")

    def predict(self, series: list[list[float]], horizon: int):
        inputs = [self.torch.tensor(values, dtype=self.torch.float32) for values in series]
        with self.torch.inference_mode():
            predictions = self.pipeline.predict(inputs=inputs, prediction_length=horizon, limit_prediction_length=True)
        return predictions.cpu().numpy()

    def runtime(self) -> dict:
        return {"python": platform.python_version(), "device": "cpu", "dtype": "float32", "torch_threads": 2,
                **{name: importlib.metadata.version(name) for name in
                   ("torch", "chronos-forecasting", "transformers", "huggingface-hub", "numpy")}}
