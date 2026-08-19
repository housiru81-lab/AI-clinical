"""Production web service for the frozen M2_FINAL calculator.

This service serves the static calculator and calls the validated R bridge for
every prediction. It never writes, refits, recalibrates, or alters model data.
"""

from __future__ import annotations

import json
import math
import mimetypes
import os
import shutil
import subprocess
import sys
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any


VERSION = "1.0.0"
ROOT = Path(__file__).resolve().parent
STATIC_DIR = ROOT / "frontend"
R_BRIDGE = ROOT / "scripts" / "predict_m2_api_bridge.R"
R_SCRIPT = os.environ.get("R_SCRIPT", "Rscript")
REQUIRED_FIELDS = ("age", "amh", "infertility_duration", "waist_baseline", "fat_loss_percent")
HARD_INPUT_RANGES = {
    "age": (20.0, 45.0),
    "amh": (0.0, 20.0),
    "infertility_duration": (0.0, 240.0),
    "waist_baseline": (50.0, 150.0),
    "fat_loss_percent": (-5.0, 15.0),
}
STATIC_FILES = {"/": "index.html", "/index.html": "index.html", "/styles.css": "styles.css", "/app.js": "app.js"}


def send_json(handler: BaseHTTPRequestHandler, status: int, payload: dict[str, Any]) -> None:
    body = json.dumps(payload, ensure_ascii=False, allow_nan=False).encode("utf-8")
    handler.send_response(status)
    handler.send_header("Content-Type", "application/json; charset=utf-8")
    handler.send_header("Content-Length", str(len(body)))
    handler.send_header("Cache-Control", "no-store")
    handler.end_headers()
    handler.wfile.write(body)


def parse_inputs(payload: Any) -> dict[str, float]:
    if not isinstance(payload, dict):
        raise ValueError("Request body must be a JSON object.")
    values: dict[str, float] = {}
    for field in REQUIRED_FIELDS:
        if field not in payload:
            raise ValueError(f"Missing required field: {field}.")
        if isinstance(payload[field], bool):
            raise ValueError(f"{field} must be a finite number.")
        try:
            value = float(payload[field])
        except (TypeError, ValueError) as exc:
            raise ValueError(f"{field} must be a finite number.") from exc
        if not math.isfinite(value):
            raise ValueError(f"{field} must be a finite number.")
        lower, upper = HARD_INPUT_RANGES[field]
        if value < lower or value > upper:
            raise ValueError(f"{field} must be within {lower:g} to {upper:g}.")
        values[field] = value
    return values


def r_number(value: float) -> str:
    return format(value, ".17g")


def parse_bridge_output(output: str) -> dict[str, str]:
    result: dict[str, str] = {}
    accepted = {"probability", "percentage", "model", "outcome", "minimum", "maximum", "sd", "warning"}
    for line in output.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            if key in accepted:
                result[key] = value
    missing = accepted.difference(result)
    if missing:
        raise RuntimeError(f"Prediction bridge returned incomplete output: missing {', '.join(sorted(missing))}.")
    return result


def resolved_rscript() -> str:
    if Path(R_SCRIPT).is_file() or shutil.which(R_SCRIPT):
        return R_SCRIPT
    raise RuntimeError("Rscript executable was not found in the runtime environment.")


def run_prediction(values: dict[str, float]) -> dict[str, Any]:
    if not R_BRIDGE.is_file():
        raise RuntimeError("R prediction bridge is unavailable.")
    completed = subprocess.run(
        [
            resolved_rscript(), "--vanilla", str(R_BRIDGE),
            r_number(values["age"]), r_number(values["amh"]),
            r_number(values["infertility_duration"]), r_number(values["waist_baseline"]),
            r_number(values["fat_loss_percent"]),
        ],
        cwd=ROOT,
        text=True,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=120,
        check=False,
    )
    if completed.returncode != 0:
        raise RuntimeError("Frozen prediction engine returned an error.")
    parsed = parse_bridge_output(completed.stdout)
    warnings = [] if parsed["warning"] == "" else parsed["warning"].split("\x1f")
    return {
        "predicted_probability": float(parsed["probability"]),
        "predicted_percentage": parsed["percentage"],
        "model": parsed["model"],
        "outcome": parsed["outcome"],
        "model_variation": {
            "minimum_MI_probability": float(parsed["minimum"]),
            "maximum_MI_probability": float(parsed["maximum"]),
            "SD_MI_probability": float(parsed["sd"]),
        },
        "warning": warnings,
    }


class CalculatorHandler(BaseHTTPRequestHandler):
    server_version = "M2Calculator/1.0.0"

    def log_message(self, fmt: str, *args: Any) -> None:
        # Operational request status only: never log input values or prediction results.
        sys.stderr.write("%s - %s\n" % (self.log_date_time_string(), fmt % args))

    def do_GET(self) -> None:  # noqa: N802
        path = self.path.split("?", 1)[0]
        if path == "/health":
            send_json(self, HTTPStatus.OK, {"status": "ok", "model": "M2_FINAL", "version": VERSION})
            return
        filename = STATIC_FILES.get(path)
        if filename is None:
            send_json(self, HTTPStatus.NOT_FOUND, {"error": "Not found."})
            return
        file_path = STATIC_DIR / filename
        if not file_path.is_file():
            send_json(self, HTTPStatus.INTERNAL_SERVER_ERROR, {"error": "Static application asset unavailable."})
            return
        body = file_path.read_bytes()
        content_type = mimetypes.guess_type(file_path.name)[0] or "application/octet-stream"
        if content_type.startswith("text/") or content_type in {"application/javascript", "application/json"}:
            content_type += "; charset=utf-8"
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self) -> None:  # noqa: N802
        if self.path != "/predict":
            send_json(self, HTTPStatus.NOT_FOUND, {"error": "Not found."})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length <= 0 or length > 100_000:
                raise ValueError("Request body is invalid.")
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
            result = run_prediction(parse_inputs(payload))
        except json.JSONDecodeError:
            send_json(self, HTTPStatus.BAD_REQUEST, {"error": "Request body must contain valid JSON."})
        except ValueError as exc:
            send_json(self, HTTPStatus.UNPROCESSABLE_ENTITY, {"error": str(exc)})
        except subprocess.TimeoutExpired:
            send_json(self, HTTPStatus.INTERNAL_SERVER_ERROR, {"error": "Prediction request timed out."})
        except Exception:  # Deliberately do not expose engine internals in public responses.
            send_json(self, HTTPStatus.INTERNAL_SERVER_ERROR, {"error": "Prediction service is temporarily unavailable."})
        else:
            send_json(self, HTTPStatus.OK, result)


def main() -> None:
    port = int(os.environ.get("PORT", "8000"))
    server = ThreadingHTTPServer(("0.0.0.0", port), CalculatorHandler)
    print(f"M2 calculator v{VERSION} listening on port {port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
