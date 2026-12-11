#!/usr/bin/env python3
"""Minimal HTTP health server and job-scoped Render keep-alive pinger."""

from __future__ import annotations

import json
import os
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

STATE_FILE = Path(os.environ.get("RUNNER_STATE_FILE", "/tmp/runner-state"))
RUNNER_NAME = os.environ.get("RUNNER_NAME", "render-oci-runner")
PORT = int(os.environ.get("PORT", "10000"))
RENDER_EXTERNAL_URL = os.environ.get("RENDER_EXTERNAL_URL", "").strip().rstrip("/")
KEEPALIVE_MODE = os.environ.get("KEEPALIVE_MODE", "job_only").strip().lower()
KEEPALIVE_INTERVAL_SECONDS = max(
    60, int(os.environ.get("KEEPALIVE_INTERVAL_SECONDS", "480"))
)


def read_runner_state() -> str:
    try:
        return STATE_FILE.read_text(encoding="utf-8").strip() or "starting"
    except OSError:
        return "starting"


def is_worker_active() -> bool:
    """Detect whether GitHub Actions Runner.Worker is actively executing a job."""
    proc_root = Path("/proc")
    if not proc_root.is_dir():
        return False

    for entry in proc_root.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            cmdline = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        if b"Runner.Worker" in cmdline:
            return True
    return False


def keepalive_loop() -> None:
    """Ping RENDER_EXTERNAL_URL/healthz while a job is active (or always) to prevent 15m idle sleep."""
    if not RENDER_EXTERNAL_URL:
        print("[keepalive] RENDER_EXTERNAL_URL not set; external keep-alive disabled.", flush=True)
        return

    if KEEPALIVE_MODE not in {"job_only", "always"}:
        print(f"[keepalive] Mode '{KEEPALIVE_MODE}' disables external keep-alive.", flush=True)
        return

    health_url = f"{RENDER_EXTERNAL_URL}/healthz"
    print(
        f"[keepalive] Enabled (mode={KEEPALIVE_MODE}, interval={KEEPALIVE_INTERVAL_SECONDS}s, target={health_url})",
        flush=True,
    )

    last_ping = 0.0
    while True:
        time.sleep(30)
        should_ping = KEEPALIVE_MODE == "always" or is_worker_active()
        if not should_ping:
            continue

        now = time.monotonic()
        if now - last_ping < KEEPALIVE_INTERVAL_SECONDS:
            continue

        req = urllib.request.Request(
            health_url,
            headers={"User-Agent": "render-runner-keepalive/1.0"},
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                print(f"[keepalive] GET {health_url} -> {resp.status}", flush=True)
                last_ping = now
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            print(f"[keepalive] Ping failed: {exc}", flush=True)


class HealthHandler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:  # noqa: N802
        if self.path not in {"/", "/healthz"}:
            self.send_response(404)
            self.end_headers()
            return

        payload = json.dumps(
            {
                "status": "ok",
                "runner": RUNNER_NAME,
                "state": read_runner_state(),
                "worker_active": is_worker_active(),
            }
        ).encode("utf-8")

        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        # Suppress noisy per-request logs; Render already logs inbound HTTP requests.
        return


def main() -> None:
    thread = threading.Thread(target=keepalive_loop, daemon=True)
    thread.start()

    server = ThreadingHTTPServer(("0.0.0.0", PORT), HealthHandler)
    print(f"[health] Listening on 0.0.0.0:{PORT}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
