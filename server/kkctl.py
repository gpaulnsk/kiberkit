#!/usr/bin/env python3
"""Local admin CLI for kk_control. Run only on the VPS loopback."""

import base64
import json
import sys
import urllib.error
import urllib.request

TOKEN_FILE = "/opt/kiberkit-control/admin.token"
BASE = "http://127.0.0.1:8098"


def request(method, path, body=None):
    with open(TOKEN_FILE, "r", encoding="ascii") as f:
        token = f.read().strip()
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Admin-Token", token)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        print(e.read().decode("utf-8", "replace"))
        raise SystemExit(1)


def main():
    args = sys.argv[1:]
    if not args:
        print("usage: kkctl status|requests|clients|reports|report <base64-url> [<base64-probes>]|approve <id> [slot]|reject <id>|reprofile <id>|revoke <id>|export <client_id>|import <base64-json>|auto-approve on|off|tls-rotate|tls-status", file=sys.stderr)
        return 2
    cmd = args[0]
    if cmd == "status":
        return print(json.dumps(request("GET", "/api/v2/admin/status"), ensure_ascii=False))
    if cmd == "requests":
        return print(json.dumps(request("GET", "/api/v2/admin/requests"), ensure_ascii=False))
    if cmd == "clients":
        return print(json.dumps(request("GET", "/api/v2/admin/clients"), ensure_ascii=False))
    if cmd == "reports":
        return print(json.dumps(request("GET", "/api/v2/admin/reports"), ensure_ascii=False))
    if cmd == "report":
        if len(args) < 2:
            raise SystemExit("report requires base64-encoded URL")
        try:
            url = base64.b64decode(args[1], validate=True).decode("utf-8")
        except Exception:
            raise SystemExit("invalid base64 URL")
        body = {"url": url, "client_version": "admin"}
        if len(args) >= 3 and args[2]:
            try:
                probes = json.loads(base64.b64decode(args[2], validate=True).decode("utf-8"))
            except Exception:
                raise SystemExit("invalid base64 probes")
            if not isinstance(probes, dict):
                raise SystemExit("probes must be a JSON object")
            body["probes"] = probes
        return print(json.dumps(request("POST", "/api/v2/admin/report", body), ensure_ascii=False))
    if cmd == "approve":
        if len(args) < 2:
            raise SystemExit("approve requires request id")
        body = {}
        if len(args) >= 3 and args[2]:
            body["slot"] = int(args[2])
        return print(json.dumps(request("POST", "/api/v2/admin/requests/" + args[1] + "/approve", body), ensure_ascii=False))
    if cmd == "reject":
        if len(args) < 2:
            raise SystemExit("reject requires request id")
        return print(json.dumps(request("POST", "/api/v2/admin/requests/" + args[1] + "/reject", {}), ensure_ascii=False))
    if cmd == "reprofile":
        if len(args) < 2:
            raise SystemExit("reprofile requires request id")
        return print(json.dumps(request("POST", "/api/v2/admin/requests/" + args[1] + "/reprofile", {}), ensure_ascii=False))
    if cmd == "revoke":
        if len(args) < 2:
            raise SystemExit("revoke requires client id")
        return print(json.dumps(request("POST", "/api/v2/admin/clients/" + args[1] + "/revoke", {}), ensure_ascii=False))
    if cmd == "export":
        if len(args) < 2:
            raise SystemExit("export requires client id")
        return print(json.dumps(request("GET", "/api/v2/admin/clients/" + args[1] + "/export"), ensure_ascii=False))
    if cmd == "auto-approve":
        if len(args) < 2 or args[1].lower() not in ("on", "off", "enable", "disable"):
            raise SystemExit("auto-approve requires on|off")
        enabled = args[1].lower() in ("on", "enable")
        return print(json.dumps(request("POST", "/api/v2/admin/auto-approve", {"enabled": enabled}), ensure_ascii=False))
    if cmd == "tls-rotate":
        return print(json.dumps(request("POST", "/api/v2/admin/tls/rotate", {}), ensure_ascii=False))
    if cmd == "tls-status":
        return print(json.dumps(request("GET", "/api/v2/admin/status").get("tls", {}), ensure_ascii=False))
    if cmd == "import":
        if len(args) < 2:
            raise SystemExit("import requires base64-encoded JSON")
        try:
            payload = json.loads(base64.b64decode(args[1], validate=True).decode("utf-8"))
        except Exception:
            raise SystemExit("invalid base64 JSON")
        if not isinstance(payload, dict):
            raise SystemExit("import payload must be a JSON object")
        return print(json.dumps(request("POST", "/api/v2/admin/clients/import", payload), ensure_ascii=False))
    print("unknown command", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
