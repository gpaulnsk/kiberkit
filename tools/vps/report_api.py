#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""report_api.py - minimal intake for kit analyzer reports.

POST /api/report  with header X-Kit-Token: <token>
  - token must exist in /opt/kit-tokens.json (client -> token)
  - body <= 200 KB, valid JSON with schema=1
  - rate limit: 5 reports per hour per client
  - writes /opt/kit-inbox/<client>-<timestamp>.json
GET  /health -> ok

Runs on 127.0.0.1:8099 behind Caddy. Stdlib only.
"""

from __future__ import annotations

import json
import os
import time
from collections import defaultdict, deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKENS_FILE = "/opt/kit-tokens.json"
INBOX = "/opt/kit-inbox"
MAX_BODY = 200 * 1024
RATE_LIMIT = 5
RATE_WINDOW = 3600
PORT = 8099

os.makedirs(INBOX, exist_ok=True)
_hits: dict[str, deque] = defaultdict(deque)


def load_tokens() -> dict[str, str]:
    try:
        with open(TOKENS_FILE, encoding="utf-8") as fh:
            data = json.load(fh)
        return {str(k): str(v) for k, v in data.items()}
    except Exception:
        return {}


class Handler(BaseHTTPRequestHandler):
    server_version = "kit-api/1"

    def _json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/health":
            self._json(200, {"ok": True})
            return
        self._json(404, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802
        if self.path != "/api/report":
            self._json(404, {"error": "not found"})
            return

        token = (self.headers.get("X-Kit-Token") or "").strip()
        tokens = load_tokens()
        client = next((c for c, t in tokens.items() if t == token), None)
        if not token or client is None:
            self._json(401, {"error": "unknown token"})
            return

        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > MAX_BODY:
            self._json(413, {"error": "body size"})
            return

        now = time.time()
        q = _hits[client]
        while q and now - q[0] > RATE_WINDOW:
            q.popleft()
        if len(q) >= RATE_LIMIT:
            self._json(429, {"error": "rate limit"})
            return

        raw = self.rfile.read(length)
        try:
            data = json.loads(raw.decode("utf-8"))
        except Exception:
            self._json(400, {"error": "invalid json"})
            return
        if data.get("schema") != 1:
            self._json(400, {"error": "unsupported schema"})
            return

        stamp = time.strftime("%Y%m%d-%H%M%S")
        path = os.path.join(INBOX, "%s-%s.json" % (client, stamp))
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=1)
        q.append(now)
        self._json(200, {"ok": True, "saved": os.path.basename(path)})

    def log_message(self, fmt: str, *args) -> None:  # silence stdout noise
        return


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
