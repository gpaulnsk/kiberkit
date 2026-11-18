#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""admin_server.py - local web admin for the kit registry (stage 3.5).

Serves on 127.0.0.1:8098 with HTTP Basic auth:
  /                 table: slot, client, status, kit, last connection, traffic,
                    delivery, actions
  /download/<slot>  clientN.zip from kiberkit-client-distr
  POST /action      revoke / rotate token / share / unshare / export

Mutations call tools/clients.py with --apply, so the registry stays the single
source of truth. Last connection comes from the VPS WG monitor
(/opt/kit-wg-state.json), cached for 60 seconds.

Credentials: data/admin.json (0600, gitignored), generated on first start.
Default bind is loopback only; --host 0.0.0.0 exposes it to the LAN (auth still
required, but think twice).

Stdlib only.
"""

from __future__ import annotations

import argparse
import base64
import hmac
import html
import json
import secrets
import subprocess
import sys
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
REG = DATA / "clients.json"
CRED = DATA / "admin.json"
DIST = ROOT / "kiberkit-client-distr" / "client-profiles"
CLI = ROOT / "tools" / "clients.py"
VPS = "root@46.226.165.226"
WG_STATE = "/opt/kit-wg-state.json"
CSRF = secrets.token_urlsafe(24)

_mon = {"at": 0.0, "peers": {}, "updated": ""}


def ensure_creds() -> dict:
    if CRED.is_file():
        try:
            data = json.loads(CRED.read_text(encoding="utf-8"))
            if data.get("user") and data.get("password"):
                return data
        except Exception:
            pass
    data = {"user": "admin", "password": secrets.token_urlsafe(15)}
    DATA.mkdir(parents=True, exist_ok=True)
    CRED.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    try:
        CRED.chmod(0o600)
    except Exception:
        pass
    print("admin credentials created: user=%s password=%s" % (data["user"], data["password"]))
    print("saved to %s (0600, gitignored)" % CRED)
    return data


def check_password(user: str, password: str) -> bool:
    cred = ensure_creds()
    return (hmac.compare_digest(user, str(cred.get("user")))
            and hmac.compare_digest(password, str(cred.get("password"))))


def load_registry() -> dict:
    try:
        data = json.loads(REG.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {"clients": []}
    except Exception:
        return {"clients": []}


def monitor_peers() -> dict:
    if time.time() - _mon["at"] < 60:
        return _mon["peers"]
    peers, updated = {}, ""
    try:
        res = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", VPS, "cat " + WG_STATE],
            capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=25)
        data = json.loads(res.stdout or "{}")
        peers = data.get("peers") or {}
        updated = data.get("updated_at") or ""
    except Exception:
        peers, updated = {}, ""
    _mon.update(at=time.time(), peers=peers, updated=updated)
    return peers


def run_cli(args: list[str]) -> str:
    res = subprocess.run([sys.executable, str(CLI)] + args,
                         capture_output=True, text=True, encoding="utf-8",
                         errors="replace", timeout=600)
    out = (res.stdout or "") + (res.stderr or "")
    return out.strip() or ("exit code %d" % res.returncode)


def page(reg: dict, message: str = "", error: bool = False) -> bytes:
    peers = monitor_peers()
    clients = sorted(reg.get("clients") or [], key=lambda c: c.get("slot") or 0)
    active = [c for c in clients if c.get("status") != "revoked"]
    updated = reg.get("updated_at") or "-"
    rows = []
    for c in clients:
        slot = c.get("slot")
        d = c.get("delivery") or {}
        peer = peers.get(str(slot)) or {}
        hs = int(peer.get("last_handshake") or 0)
        seen = time.strftime("%Y-%m-%d %H:%M", time.gmtime(hs)) if hs else "никогда"
        days = int((time.time() - hs) // 86400) if hs else None
        mb = peer.get("traffic_mb") if peer else c.get("traffic_mb")
        revoked = c.get("status") == "revoked"
        status = "отозван" if revoked else "активен"
        delivery = "-"
        if d.get("token"):
            delivery = "до %s, %s/%s" % (
                str(d.get("expires_at") or "")[:10],
                d.get("downloads") or 0, d.get("max_downloads") or 0)
            if d.get("code_used_at"):
                delivery += ", код использован"
        actions = ""
        if not revoked:
            actions += ('<a class="btn" href="/download/%s">ZIP</a>' % slot)
            actions += ('<form method="post" action="/action">'
                        '<input type="hidden" name="csrf" value="%s">'
                        '<input type="hidden" name="slot" value="%s">'
                        '<input type="hidden" name="cmd" value="share">'
                        '<button class="btn">Ссылка+код</button></form>' % (CSRF, slot))
            actions += ('<form method="post" action="/action">'
                        '<input type="hidden" name="csrf" value="%s">'
                        '<input type="hidden" name="slot" value="%s">'
                        '<input type="hidden" name="cmd" value="rotate">'
                        '<button class="btn">Токен</button></form>' % (CSRF, slot))
            actions += ('<form method="post" action="/action" '
                        'onsubmit="return confirm(\'Отозвать доступ %s?\')">'
                        '<input type="hidden" name="csrf" value="%s">'
                        '<input type="hidden" name="slot" value="%s">'
                        '<input type="hidden" name="cmd" value="revoke">'
                        '<button class="btn danger">Отозвать</button></form>' % (c.get("id"), CSRF, slot))
        else:
            actions = '<span class="muted">—</span>'
        rows.append(
            "<tr%s><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td>"
            "<td>%s</td><td>%s</td><td>%s</td><td>%s</td><td class=\"act\">%s</td></tr>" % (
                ' class="rev"' if revoked else '',
                slot, html.escape(str(c.get("id") or "")),
                html.escape(str(c.get("name") or "")), status,
                html.escape(str(c.get("kit_version") or "")), seen,
                "-" if days is None else days, mb, html.escape(delivery), actions))
    msg = ""
    if message:
        msg = '<pre class="%s">%s</pre>' % ("err" if error else "out", html.escape(message))
    doc = """<!doctype html><html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>КИБЕРПОРТАЛ — админка</title>
<style>
:root{color-scheme:dark}body{margin:0;padding:24px;background:#0d0b14;color:#e9e4f5;
font:14px/1.45 -apple-system,"Segoe UI",Roboto,sans-serif}
h1{font-size:20px;margin:0 0 4px}.meta{color:#9b91b5;margin:0 0 18px}
table{border-collapse:collapse;width:100%%}th,td{border-bottom:1px solid #2a2240;padding:8px 6px;text-align:left}
th{color:#a99cc7;font-weight:600;font-size:12px;text-transform:uppercase;letter-spacing:.4px}
tr.rev{opacity:.5}.muted{color:#7d7395}.act{white-space:nowrap;display:flex;gap:4px}
.btn{display:inline-block;padding:5px 9px;border:1px solid #4a3a72;border-radius:8px;
background:#221838;color:#fff;font-size:12px;text-decoration:none;cursor:pointer;margin:0}
.btn:hover{background:#2f2150}.danger{border-color:#7a2c3a;background:#3a1620}
.danger:hover{background:#511e2b}.out,.err{margin-top:16px;padding:12px;border-radius:10px;
background:#14101f;border:1px solid #2a2240;white-space:pre-wrap;max-height:320px;overflow:auto}
.err{border-color:#7a2c3a;color:#f0a4a4}
form{display:inline}
</style></head><body>
<h1>КИБЕРПОРТАЛ // X — админка</h1>
<p class="meta">активных: %d | реестр: %s | WG-монитор: %s</p>
%s
<table><thead><tr><th>слот</th><th>id</th><th>имя</th><th>статус</th><th>кит</th>
<th>последнее соединение</th><th>дней</th><th>МБ</th><th>выдача</th><th></th></tr></thead>
<tbody>%s</tbody></table>
<p class="meta" style="margin-top:18px">Действия выполняются локально через
tools\\clients.py --apply. Обновить: страница сама перечитывает реестр.</p>
</body></html>""" % (len(active), html.escape(updated), html.escape(_mon["updated"] or "нет данных"),
                    msg, "\n".join(rows))
    return doc.encode("utf-8")


class Handler(BaseHTTPRequestHandler):
    server_version = "kit-admin/1"

    def _auth(self) -> bool:
        head = self.headers.get("Authorization") or ""
        if not head.startswith("Basic "):
            return False
        try:
            raw = base64.b64decode(head[6:]).decode("utf-8")
            user, password = raw.split(":", 1)
        except Exception:
            return False
        return check_password(user, password)

    def _send(self, code: int, body: bytes, ctype: str = "text/html; charset=utf-8",
              extra: dict | None = None) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        for key, value in (extra or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def _deny(self) -> None:
        self._send(401, b"auth required", "text/plain; charset=utf-8",
                   {"WWW-Authenticate": 'Basic realm="kiberkit admin", charset="UTF-8"'})

    def do_GET(self) -> None:  # noqa: N802
        if not self._auth():
            self._deny()
            return
        if self.path in ("/", "/index.html"):
            self._send(200, page(load_registry()))
            return
        if self.path.startswith("/download/"):
            try:
                slot = int(self.path.rsplit("/", 1)[-1])
            except ValueError:
                self._send(400, b"bad slot", "text/plain; charset=utf-8")
                return
            reg = load_registry()
            client = next((c for c in reg.get("clients") or []
                           if c.get("slot") == slot and c.get("status") != "revoked"), None)
            if not client:
                self._send(404, b"no active client on this slot", "text/plain; charset=utf-8")
                return
            path = DIST / ("%s.zip" % client["id"])
            if not path.is_file():
                self._send(404, b"zip not built: run export", "text/plain; charset=utf-8")
                return
            self._send(200, path.read_bytes(), "application/zip",
                       {"Content-Disposition": 'attachment; filename="%s.zip"' % client["id"]})
            return
        self._send(404, b"not found", "text/plain; charset=utf-8")

    def do_POST(self) -> None:  # noqa: N802
        if not self._auth():
            self._deny()
            return
        if self.path != "/action":
            self._send(404, b"not found", "text/plain; charset=utf-8")
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        form = parse_qs(self.rfile.read(length).decode("utf-8", "replace"))
        if (form.get("csrf") or [""])[0] != CSRF:
            self._send(403, b"bad csrf token", "text/plain; charset=utf-8")
            return
        try:
            slot = int((form.get("slot") or ["0"])[0])
        except ValueError:
            slot = 0
        cmd = (form.get("cmd") or [""])[0]
        if not (3 <= slot <= 254):
            self._send(400, b"bad slot", "text/plain; charset=utf-8")
            return
        actions = {
            "share": ["share", "--slot", str(slot), "--ttl", "7d", "--downloads", "3", "--apply"],
            "unshare": ["unshare", "--slot", str(slot), "--apply"],
            "rotate": ["rotate", "--slot", str(slot), "--token", "--apply"],
            "revoke": ["revoke", "--slot", str(slot), "--apply"],
            "export": ["export", "--slot", str(slot)],
        }
        args = actions.get(cmd)
        if not args:
            self._send(400, b"unknown action", "text/plain; charset=utf-8")
            return
        out = run_cli(args)
        self._send(200, page(load_registry(), out, error=("ERROR" in out or "отказ" in out)))

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), fmt % args))


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="локальная админка кита")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8098)
    ap.add_argument("--no-browser", action="store_true")
    args = ap.parse_args(argv)
    creds = ensure_creds()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    url = "http://%s:%d/" % (args.host, args.port)
    print("admin: %s (user=%s)" % (url, creds["user"]))
    if not args.no_browser:
        threading.Timer(0.7, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
