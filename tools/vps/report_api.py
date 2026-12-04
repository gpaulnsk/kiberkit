#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""report_api.py - analyzer reports + private profile delivery (stage 3.3).

POST /api/report   X-Kit-Token: <token>  -> /opt/kit-inbox/<client>-<stamp>.json
GET  /api/auth/<token>/<file>            -> Caddy forward_auth: expiry + limit
POST /api/claim    {"code": "K7M4P2QX"}  -> {"url": "/p/<token>/<file>"}
GET  /health                             -> ok

Files:
  /opt/kit-tokens.json          client -> report token (uploaded by clients.py)
  /opt/kit-delivery.json        tokens/codes for profile delivery (clients.py)
  /opt/kit-delivery-state.json  downloads and used codes (written here)
  /var/www/kit-private/<token>/<client>.zip  (served by Caddy after auth)

Runs on 127.0.0.1:8099 behind Caddy. Stdlib only.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import shutil
import threading
import time
from collections import defaultdict, deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKENS_FILE = "/opt/kit-tokens.json"
LEASE_FILE = "/opt/kit-leases.json"
LEASE_TTL = 900
SUPPORT_FILE = "/opt/kit-support-token.txt"
DELIVERY_FILE = "/opt/kit-delivery.json"
STATE_FILE = "/opt/kit-delivery-state.json"
INBOX = "/opt/kit-inbox"
PROFILE_DIR = "/opt/kit-profiles"
PROFILE_LIMIT = 20
MAX_BODY = 200 * 1024
MAX_CLAIM_BODY = 4 * 1024
RATE_LIMIT = 30
RATE_WINDOW = 3600
CODE_RATE = 5
CODE_GLOBAL = 200
PORT = 8099

CODE_RE = re.compile(r"^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$")
AUTH_RE = re.compile(r"^/api/auth/([A-Za-z0-9_-]{20,64})/([A-Za-z0-9._-]{1,64})$")

os.makedirs(INBOX, exist_ok=True)
_lock = threading.Lock()
_hits: dict[str, deque] = defaultdict(deque)
_global: deque = deque()


def load_json(path: str, default):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def save_json(path: str, data) -> None:
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def load_tokens() -> dict[str, str]:
    data = load_json(TOKENS_FILE, {})
    return {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}


def support_token() -> str:
    try:
        with open(SUPPORT_FILE, encoding="utf-8") as fh:
            return fh.read().strip()
    except Exception:
        return ""


def normalize_code(raw) -> str:
    return re.sub(r"[^A-Z0-9]", "", str(raw or "").upper())


def client_ip(handler) -> str:
    fwd = handler.headers.get("X-Forwarded-For") or ""
    return (fwd.split(",")[0].strip() or handler.client_address[0]) if fwd else handler.client_address[0]


def allow_claim(ip: str) -> bool:
    now = time.time()
    with _lock:
        q = _hits[ip]
        while q and q[0] < now - RATE_WINDOW:
            q.popleft()
        if len(q) >= CODE_RATE:
            return False
        q.append(now)
        while _global and _global[0] < now - RATE_WINDOW:
            _global.popleft()
        if len(_global) >= CODE_GLOBAL:
            return False
        _global.append(now)
    return True


class Handler(BaseHTTPRequestHandler):
    server_version = "kit-api/2"

    def _json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    # ------------------------------------------------------------ GET
    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/health":
            self._json(200, {"ok": True})
            return
        if self.path.split("?", 1)[0] == "/api/profile":
            self._profile()
            return
        match = AUTH_RE.match(self.path)
        if match:
            self._auth(match.group(1), match.group(2))
            return
        self._json(404, {"error": "not found"})

    def _profile(self) -> None:
        token = (self.headers.get("X-Kit-Token") or "").strip()
        tokens = load_tokens()
        client = next((c for c, t in tokens.items() if t == token), None)
        if not token or client is None:
            self._json(401, {"error": "unknown token"})
            return
        if not re.fullmatch(r"client[0-9]+", client):
            self._json(404, {"error": "no profile"})
            return
        manifest = load_json("/var/www/kit/latest.json", {})
        version = str(manifest.get("version") or "")
        if not version:
            self._json(404, {"error": "no manifest"})
            return
        path = os.path.join(PROFILE_DIR, version, client + ".zip")
        if not os.path.isfile(path):
            self._json(404, {"error": "no profile"})
            return
        now = time.time()
        with _lock:
            q = _hits["profile:" + client]
            while q and q[0] < now - RATE_WINDOW:
                q.popleft()
            if len(q) >= PROFILE_LIMIT:
                self._json(429, {"error": "too many downloads"})
                return
            q.append(now)
        entry = (manifest.get("profiles") or {}).get(client) or {}
        size = os.path.getsize(path)
        self.send_response(200)
        self.send_header("Content-Type", "application/zip")
        self.send_header("Content-Length", str(size))
        self.send_header("X-Profile-Sha256", str(entry.get("sha256") or ""))
        self.send_header("X-Profile-Version", version)
        self.send_header("Content-Disposition", 'attachment; filename="%s.zip"' % client)
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        with open(path, "rb") as fh:
            shutil.copyfileobj(fh, self.wfile)

    def _auth(self, token: str, filename: str) -> None:
        delivery = load_json(DELIVERY_FILE, {})
        entry = (delivery.get("tokens") or {}).get(token)
        if not isinstance(entry, dict) or entry.get("file") != filename:
            self._json(404, {"error": "unknown link"})
            return
        if int(entry.get("expires") or 0) < time.time():
            self._json(410, {"error": "link expired"})
            return
        limit = int(entry.get("max") or 0)
        with _lock:
            state = load_json(STATE_FILE, {})
            tokens_state = state.setdefault("tokens", {})
            item = tokens_state.setdefault(token, {"downloads": 0})
            if limit and int(item.get("downloads") or 0) >= limit:
                self._json(410, {"error": "download limit reached"})
                return
            item["downloads"] = int(item.get("downloads") or 0) + 1
            item["last"] = int(time.time())
            save_json(STATE_FILE, state)
        self._json(200, {"ok": True, "client": entry.get("client")})

    # ------------------------------------------------------------ POST
    def do_POST(self) -> None:  # noqa: N802
        if self.path == "/api/claim":
            self._claim()
            return
        if self.path == "/api/rdp-key":
            self._rdp_key()
            return
        if self.path.split("?", 1)[0] == "/api/lease":
            self._lease()
            return
        if self.path.split("?", 1)[0] == "/api/lease/release":
            self._lease_release()
            return
        if self.path != "/api/report":
            self._json(404, {"error": "not found"})
            return

        token = (self.headers.get("X-Kit-Token") or "").strip()
        tokens = load_tokens()
        client = next((c for c, t in tokens.items() if t == token), None)
        is_support = bool(token) and hmac.compare_digest(token, support_token() or "\x00")
        if not token or (client is None and not is_support):
            self._json(401, {"error": "unknown token"})
            return

        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            self._json(413, {"error": "bad size"})
            return
        raw = self.rfile.read(length)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            self._json(400, {"error": "bad json"})
            return
        if not isinstance(payload, dict) or payload.get("schema") != 1:
            self._json(400, {"error": "bad schema"})
            return

        now = time.time()
        key = (client if client else "support:" + client_ip(self))
        limit = RATE_LIMIT if client else 5
        with _lock:
            q = _hits["report:" + key]
            while q and q[0] < now - RATE_WINDOW:
                q.popleft()
            if len(q) >= limit:
                self._json(429, {"error": "too many reports"})
                return
            q.append(now)

        stamp = time.strftime("%Y%m%d-%H%M%S", time.gmtime(now))
        if client:
            name = "%s-%s.json" % (client, stamp)
        else:
            host = re.sub(r"[^A-Za-z0-9._-]", "_", str(payload.get("host") or "unknown"))[:40]
            name = "support-%s-%s.json" % (host, stamp)
        with open(os.path.join(INBOX, name), "w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=1)
        self._json(200, {"ok": True, "saved": name, "client": client or "support"})

    def _claim(self) -> None:
        ip = client_ip(self)
        if not allow_claim(ip):
            self._json(429, {"error": "too many attempts"})
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_CLAIM_BODY:
            self._json(400, {"error": "bad size"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception:
            payload = {}
        code = normalize_code(payload.get("code") if isinstance(payload, dict) else "")
        if not CODE_RE.match(code):
            time.sleep(0.3)
            self._json(404, {"error": "code not found"})
            return

        delivery = load_json(DELIVERY_FILE, {})
        codes = delivery.get("codes") or {}
        entry = None
        for candidate, value in codes.items():
            if hmac.compare_digest(candidate, code):
                entry = value
                break
        if not isinstance(entry, dict):
            time.sleep(0.3)
            self._json(404, {"error": "code not found"})
            return
        token = str(entry.get("token") or "")
        tokens = delivery.get("tokens") or {}
        item = tokens.get(token)
        if not isinstance(item, dict) or int(entry.get("expires") or 0) < time.time():
            self._json(404, {"error": "code not found"})
            return

        with _lock:
            state = load_json(STATE_FILE, {})
            used = state.setdefault("used_codes", {})
            if code in used:
                self._json(404, {"error": "code not found"})
                return
            used[code] = int(time.time())
            save_json(STATE_FILE, state)

        self._json(200, {"url": "/p/%s/%s" % (token, item.get("file"))})


    def _rdp_key(self) -> None:
        ip = client_ip(self)
        if not allow_claim(ip):
            self._json(429, {"error": "too many attempts"})
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > 4096:
            self._json(400, {"error": "bad size"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception:
            self._json(400, {"error": "bad json"})
            return
        if not isinstance(payload, dict):
            self._json(400, {"error": "bad json"})
            return
        key = str(payload.get("key") or "").strip()
        host = re.sub(r"[^A-Za-z0-9._-]", "_", str(payload.get("host") or "unknown"))[:40]
        if not (key.startswith("ssh-ed25519 ") or key.startswith("ssh-rsa ") or key.startswith("ecdsa-sha2-")):
            self._json(400, {"error": "bad key"})
            return
        if len(key) > 1000:
            self._json(413, {"error": "key too long"})
            return
        stamp = time.strftime("%Y%m%d-%H%M%S", time.gmtime())
        name = "rdp-%s-%s.json" % (host, stamp)
        with open(os.path.join(INBOX, name), "w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=1)
        self._json(200, {"ok": True, "saved": name})

    def _lease_release(self) -> None:
        token = (self.headers.get("X-Kit-Token") or "").strip()
        tokens = load_tokens()
        client = next((c for c, t in tokens.items() if t == token), None)
        is_support = bool(token) and hmac.compare_digest(token, support_token() or "\x00")
        if not token or (client is None and not is_support):
            self._json(401, {"error": "unknown token"})
            return
        from urllib.parse import urlparse, parse_qs
        q = parse_qs(urlparse(self.path).query)
        client = str((q.get("client") or [""])[0] or client or "").strip()
        machine = str((q.get("machine") or [""])[0]).strip()
        if not client or not machine:
            self._json(400, {"error": "client and machine required"})
            return
        with _lock:
            leases = load_json(LEASE_FILE, {})
            entry = leases.get(client)
            if isinstance(entry, dict) and entry.get("machine") == machine:
                del leases[client]
                save_json(LEASE_FILE, leases)
                self._json(200, {"ok": True, "released": True})
                return
        self._json(200, {"ok": True, "released": False})

    def _lease(self) -> None:
        token = (self.headers.get("X-Kit-Token") or "").strip()
        tokens = load_tokens()
        client = next((c for c, t in tokens.items() if t == token), None)
        is_support = bool(token) and hmac.compare_digest(token, support_token() or "\x00")
        if not token or (client is None and not is_support):
            self._json(401, {"error": "unknown token"})
            return
        try:
            from urllib.parse import urlparse, parse_qs
            q = parse_qs(urlparse(self.path).query)
        except Exception:
            q = {}
        client = str((q.get("client") or [""])[0] or client or "").strip()
        machine = str((q.get("machine") or [""])[0]).strip()
        host = str((q.get("host") or [""])[0]).strip()[:64]
        if not client or not machine:
            self._json(400, {"error": "client and machine required"})
            return
        now = time.time()
        with _lock:
            leases = load_json(LEASE_FILE, {})
            entry = leases.get(client)
            if isinstance(entry, dict):
                age = now - float(entry.get("ts") or 0)
                if entry.get("machine") != machine and age < LEASE_TTL:
                    self._json(409, {"in_use": True, "host": entry.get("host") or "?", "age": int(age)})
                    return
            leases[client] = {"machine": machine, "host": host, "ts": now, "ip": client_ip(self)}
            save_json(LEASE_FILE, leases)
        self._json(200, {"ok": True, "client": client})


def main() -> None:
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.serve_forever()


if __name__ == "__main__":
    main()
