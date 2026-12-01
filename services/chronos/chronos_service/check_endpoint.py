"""Authenticated endpoint smoke test; credentials never appear in command arguments."""

import json
import getpass
import os
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import Request

from chronos_service.smoke import example_request
from chronos_service.config import MODEL_ID, MODEL_REVISION


def main():
    url = os.environ.get("CHRONOS_SERVICE_URL", "").rstrip("/")
    key = os.environ.get("MODAL_KEY", "")
    secret = os.environ.get("MODAL_SECRET", "")
    if sys.stdin.isatty():
        url = url or input("Modal base URL (https://…modal.run): ").strip().rstrip("/")
        key = key or getpass.getpass("Modal Proxy Token ID (hidden): ").strip()
        secret = secret or getpass.getpass("Modal Proxy Token secret (hidden): ").strip()
    if not url or not key or not secret:
        sys.exit("Run interactively, or set CHRONOS_SERVICE_URL, MODAL_KEY, and MODAL_SECRET first.")
    parsed = urlparse(url)
    if parsed.scheme != "https" or not parsed.hostname or not parsed.hostname.endswith(".modal.run") or parsed.username or parsed.password or parsed.query or parsed.fragment:
        sys.exit("Use the HTTPS base URL printed by Modal (ending in .modal.run), without credentials or a query string.")
    request = Request(url + "/forecast", data=json.dumps(example_request()).encode(), method="POST",
                      headers={"Content-Type": "application/json", "Modal-Key": key, "Modal-Secret": secret})
    # Never follow redirects with authentication headers to another destination.
    import urllib.request
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            return None
    opener = urllib.request.build_opener(NoRedirect)
    # Verify the deployed proxy actually denies unauthenticated traffic.
    try:
        with opener.open(Request(url + "/health"), timeout=30) as response:
            sys.exit("The service accepted an unauthenticated request. Redeploy with requires_proxy_auth=True before using it.")
    except HTTPError as error:
        if error.code not in (401, 403):
            sys.exit(f"Unauthenticated check returned HTTP {error.code}; expected 401 or 403. Check the base URL.")
    except (URLError, TimeoutError):
        sys.exit("Could not reach the endpoint for its authentication check.")
    try:
        with opener.open(request, timeout=180) as response:
            result = json.load(response)
    except HTTPError as error:
        sys.exit(f"Endpoint returned HTTP {error.code}. Check authentication, deployment, and Modal logs.")
    except (URLError, TimeoutError):
        sys.exit("Could not reach the endpoint within the startup/inference timeout.")
    except json.JSONDecodeError:
        sys.exit("The endpoint did not return valid forecast JSON.")
    if (result.get("model_id") != MODEL_ID or result.get("model_revision") != MODEL_REVISION
            or result.get("horizon") != 12 or len(result.get("results", [])) != 2
            or not result.get("request_id")):
        sys.exit("The endpoint returned an unexpected response schema.")
    for prediction in result["results"]:
        if (prediction.get("point_statistic") != "median" or len(prediction.get("point", [])) != 12
                or set(prediction.get("intervals", {})) != {"80"}):
            sys.exit("The endpoint's forecast output did not match the tested service contract.")
    print(json.dumps({"status": "passed", "model_id": result["model_id"], "model_revision": result["model_revision"],
                      "request_id": result["request_id"], "horizon": result["horizon"],
                      "inference_seconds": result["inference_seconds"], "series_count": len(result["results"])}, indent=2))


if __name__ == "__main__":
    main()
