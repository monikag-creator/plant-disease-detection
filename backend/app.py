"""Small local HTTP backend serving PlantDoc AI and real YOLO inference."""
from __future__ import annotations

import base64
import io
import json
import logging
import os
import socket
import ssl
import sys
import threading
from email import policy
from email.parser import BytesParser
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import urlparse

import torch
from PIL import Image, UnidentifiedImageError
from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from src.class_parser import parse_class_name
from src.class_names import CLASS_NAMES


FRONTEND = Path(os.environ.get("PLANTDOC_FRONTEND_DIR", ROOT / "frontend")).expanduser().resolve()
WEIGHTS = Path(os.environ.get("PLANTDOC_MODEL_PATH", ROOT / "models" / "best.pt")).expanduser().resolve()
MAX_UPLOAD_BYTES = 12 * 1024 * 1024
IMAGE_SIZE = 640
LOG = logging.getLogger("plantdoc")


MODEL: YOLO | None = None
MODEL_LOCK = threading.Lock()


class PlantDocHTTPServer(ThreadingHTTPServer):
    """Avoid multiple Windows processes silently sharing the same listener."""

    allow_reuse_address = False

    def server_bind(self):
        if os.name == "nt" and hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()


def image_data_url(image: Image.Image) -> str:
    buf = io.BytesIO()
    image.convert("RGB").save(buf, format="JPEG", quality=92, optimize=True)
    return "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode("ascii")


def annotated_data_url(bgr_image) -> str:
    # Ultralytics plot() returns BGR pixels. Pillow encodes RGB.
    import cv2

    ok, encoded = cv2.imencode(".jpg", bgr_image, [int(cv2.IMWRITE_JPEG_QUALITY), 92])
    if not ok:
        raise RuntimeError("Could not encode annotated image")
    return "data:image/jpeg;base64," + base64.b64encode(encoded.tobytes()).decode("ascii")


def parse_upload(body: bytes, content_type: str) -> tuple[str, bytes]:
    message = BytesParser(policy=policy.default).parsebytes(
        b"Content-Type: " + content_type.encode("ascii", "replace") + b"\r\nMIME-Version: 1.0\r\n\r\n" + body
    )
    if not message.is_multipart():
        raise ValueError("Upload must use multipart form data")
    for part in message.iter_parts():
        if part.get_param("name", header="content-disposition") == "image":
            data = part.get_payload(decode=True) or b""
            filename = Path(part.get_filename() or "plant-image").name
            return filename, data
    raise ValueError("No image file was supplied")


def predict(filename: str, raw: bytes) -> dict:
    if len(raw) > MAX_UPLOAD_BYTES:
        raise ValueError("Image must be 12 MB or smaller")
    original = None
    temp_path = None
    results = None
    result = None
    annotated = None
    try:
        with Image.open(io.BytesIO(raw)) as im:
            im.verify()
        with Image.open(io.BytesIO(raw)) as im:
            original = im.convert("RGB")
    except (UnidentifiedImageError, OSError) as exc:
        raise ValueError("Please upload a valid JPG, PNG, or WebP image") from exc

    suffix = Path(filename).suffix.lower()
    if suffix not in {".jpg", ".jpeg", ".png", ".webp", ".bmp"}:
        suffix = ".jpg"
    try:
        with NamedTemporaryFile(suffix=suffix, delete=False) as tmp:
            temp_path = Path(tmp.name)
            tmp.write(raw)
        assert MODEL is not None
        with torch.inference_mode():
            results = MODEL.predict(
                source=str(temp_path), imgsz=IMAGE_SIZE, device="cpu", save=False, verbose=False
            )
        result = results[0]
        detections = []
        if result.boxes is not None:
            coordinates = result.boxes.xyxy.cpu().tolist()
            confidences = result.boxes.conf.cpu().tolist()
            classes = result.boxes.cls.cpu().tolist()
            for class_id, confidence, xyxy in zip(classes, confidences, coordinates):
                class_index = int(class_id)
                class_name = CLASS_NAMES[class_index]
                parsed = parse_class_name(class_name)
                bbox = {"x1": float(xyxy[0]), "y1": float(xyxy[1]), "x2": float(xyxy[2]), "y2": float(xyxy[3])}
                detections.append({
                    "class_id": class_index,
                    "class_name": class_name,
                    "plant_name": parsed["plant"],
                    "disease_name": parsed["disease"],
                    "confidence": float(confidence),
                    "bbox": bbox,
                    # Flat coordinates remain part of the prediction response.
                    **bbox,
                })
        response = {
            "filename": filename,
            "image": {"width": original.width, "height": original.height},
            "detections": detections,
            "model": "YOLO26n",
            "inference_device": "CPU",
            "image_size": IMAGE_SIZE,
        }
        response["original_image"] = image_data_url(original)
        annotated = result.plot()
        response["annotated_image"] = annotated_data_url(annotated)
        return response
    finally:
        # Ultralytics reuses its Predictor instance and otherwise retains the
        # most recent batch and Results, including decoded source image arrays.
        predictor = getattr(MODEL, "predictor", None) if MODEL is not None else None
        if predictor is not None:
            predictor.batch = None
            predictor.results = None
            predictor.dataset = None
            predictor.plotted_img = None
        if original is not None:
            original.close()
        annotated = None
        result = None
        results = None
        if temp_path is not None:
            temp_path.unlink(missing_ok=True)


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(FRONTEND), **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_GET(self):
        if urlparse(self.path).path == "/api/health":
            payload = {"status": "ok", "model": "YOLO26n", "classes": len(CLASS_NAMES)}
            self._json(200, payload)
            return
        if urlparse(self.path).path == "/":
            self.path = "/index.html"
        super().do_GET()

    def do_POST(self):
        if urlparse(self.path).path != "/api/predict":
            self._json(404, {"error": "Route not found"})
            return
        if not MODEL_LOCK.acquire(blocking=False):
            # Reject concurrent uploads before reading their bodies so inference
            # requests cannot accumulate as waiting threads with image bytes.
            self.close_connection = True
            self.send_response(503)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Retry-After", "1")
            self.send_header("Connection", "close")
            payload = json.dumps(
                {"error": "Inference is busy; retry shortly."}, separators=(",", ":")
            ).encode("utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            try:
                self.wfile.write(payload)
            except (BrokenPipeError, ConnectionResetError):
                LOG.debug("Busy response client disconnected")
            return
        body = None
        raw = None
        payload = None
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length <= 0 or length > MAX_UPLOAD_BYTES + 1024 * 1024:
                raise ValueError("Image must be 12 MB or smaller")
            body = self.rfile.read(length)
            filename, raw = parse_upload(body, self.headers.get("Content-Type", ""))
            payload = predict(filename, raw)
            self._json(200, payload)
        except ValueError as exc:
            self._json(400, {"error": str(exc)})
        except Exception:
            LOG.exception("Inference request failed")
            self._json(500, {"error": "Inference failed. Check the backend log for details."})
        finally:
            body = None
            raw = None
            payload = None
            MODEL_LOCK.release()

    def _json(self, status: int, payload: dict):
        data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            # The client disconnected before the inference response was written.
            LOG.debug("Client disconnected before the response was written")

    def log_message(self, format, *args):
        LOG.info("%s - %s", self.address_string(), format % args)


def main() -> None:
    global MODEL
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    if not WEIGHTS.is_file():
        raise FileNotFoundError(f"Trained checkpoint not found: {WEIGHTS}")
    if not FRONTEND.is_dir():
        raise FileNotFoundError(f"Frontend directory not found: {FRONTEND}")
    LOG.info("Loading trained checkpoint %s", WEIGHTS)
    MODEL = YOLO(str(WEIGHTS))
    host = os.environ.get("PLANTDOC_HOST", "0.0.0.0")
    port = int(os.environ.get("PLANTDOC_PORT", os.environ.get("PORT", "8000")))
    server = PlantDocHTTPServer((host, port), Handler)
    tls_cert = os.environ.get("PLANTDOC_TLS_CERT")
    tls_key = os.environ.get("PLANTDOC_TLS_KEY")
    if bool(tls_cert) != bool(tls_key):
        server.server_close()
        raise ValueError("Set both PLANTDOC_TLS_CERT and PLANTDOC_TLS_KEY to enable HTTPS")
    scheme = "http"
    if tls_cert and tls_key:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(certfile=tls_cert, keyfile=tls_key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        scheme = "https"
    LOG.info("PlantDoc AI ready at %s://%s:%d", scheme, host, port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        LOG.info("Stopping PlantDoc AI")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
