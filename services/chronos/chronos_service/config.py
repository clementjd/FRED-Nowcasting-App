"""Reviewed model identity and application limits; not controlled by HTTP input."""

MODEL_ID = "amazon/chronos-bolt-small"
MODEL_REVISION = "772f3d25d38aec6d914c8949dab4462e2d46f5d8"
WEIGHTS_SHA256 = "06a6a19bbe74bc10a9cd193bd4bf2bf638ae07f7e0d51653ae7ab8ea968a21dd"
CONFIG_SHA256 = "9ca0ebbe049ccebacb0546361e8aa728f0cf104cd18d1838d78d296aa317bd21"
SERVICE_VERSION = "0.1.0"
MAX_CONTEXT = 2048
MIN_CONTEXT = 12
MAX_HORIZON = 64
MAX_BATCH = 16
MAX_BODY_BYTES = 1024 * 1024
MAX_VALUE = 1e15
QUANTILE_LEVELS = (0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9)
