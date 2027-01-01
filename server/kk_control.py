#!/usr/bin/env python3
"""Kiberkit Server control plane v2.

Public client endpoints:
  POST /api/v2/request
  GET  /api/v2/request/<id>
  POST /api/v2/state
  POST /api/v2/report
  POST /api/v2/client/checkin
  POST /api/v2/client/profile

Admin endpoints (HTTPS with X-Admin-Token, SSH/kkctl):
  GET  /api/v2/admin/status
  GET  /api/v2/admin/requests
  POST /api/v2/admin/requests/<id>/approve
  POST /api/v2/admin/requests/<id>/reject
  POST /api/v2/admin/requests/<id>/reprofile
  GET  /api/v2/admin/clients
  GET  /api/v2/admin/clients/<id>/export
  POST /api/v2/admin/clients/import
  POST /api/v2/admin/clients/<id>/revoke
  GET  /api/v2/admin/reports
  POST /api/v2/admin/report

No private client keys are stored or returned. The profile template keeps
__KK_LOCAL_KEY__ for the client-side runtime.
"""

import base64
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import shutil
import socket
import sqlite3
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from html import escape as html_escape
from urllib.parse import urlparse, quote
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = os.path.join(BASE, "config.json")
DEFAULT_CONFIG = {
    "host": "127.0.0.1",
    "port": 8098,
    "db": os.path.join(BASE, "control.db"),
    "admin_token_file": os.path.join(BASE, "admin.token"),
    "wg_conf": "/opt/amnezia/wg0.conf",
    "container": "amnezia-wg",
    "interface": "wg0",
    "server_public_key": "",
    "profile_template": os.path.join(BASE, "profile.template.yaml"),
    "allowed_slots": list(range(1, 101)),
    "reserved_slots": [1, 2, 3, 4, 5, 25, 26],
    "request_ttl_seconds": 604800,
    "rate_limit_per_minute": 120,
    "rate_limit_register_per_minute": 12,
    "auto_approve_enabled": False,
    "auto_approve_until": "",
    "public_url": "",
}

LOCK = threading.Lock()
TEMPLATE_LOCK = threading.Lock()
TLS_LOCK = threading.RLock()
RATE_LOCK = threading.Lock()
RATE_BUCKETS = {}
REPORT_KEEP = 5000


def parse_iso(value):
    try:
        text = str(value or "").strip()
        if text.endswith("Z"):
            text = text[:-1] + "+00:00"
        dt = datetime.fromisoformat(text)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except Exception:
        return None


def request_expired(row):
    expires = parse_iso(row["expires"] if row is not None else None)
    return bool(expires and datetime.now(timezone.utc) > expires)


def expire_pending(conn):
    """Mark overdue pending requests as expired; approved/rejected rows stay intact."""
    cutoff = now_iso()
    conn.execute(
        "UPDATE requests SET status='expired', rejected_at=? WHERE status='pending' AND expires<>'' AND expires<?",
        (cutoff, cutoff),
    )


def client_ip(handler):
    peer = handler.client_address[0] if handler.client_address else ""
    if peer in ("127.0.0.1", "::1", "::ffff:127.0.0.1"):
        forwarded = handler.headers.get("X-Forwarded-For", "").split(",")[0].strip()
        if forwarded:
            return forwarded[:64]
    return (peer or "unknown")[:64]


def rate_allow(handler, bucket, limit):
    try:
        limit = int(limit)
    except Exception:
        limit = 120
    if limit <= 0:
        return True
    key = bucket + "|" + client_ip(handler)
    now = time.monotonic()
    cutoff = now - 60.0
    with RATE_LOCK:
        events = RATE_BUCKETS.get(key)
        if events is None:
            events = []
            RATE_BUCKETS[key] = events
        while events and events[0] < cutoff:
            events.pop(0)
        if len(events) >= limit:
            return False
        events.append(now)
        if len(RATE_BUCKETS) > 4096:
            stale = [k for k, v in RATE_BUCKETS.items() if not v or v[-1] < cutoff]
            for k in stale:
                RATE_BUCKETS.pop(k, None)
        return True


def insert_report(conn, request_id, client_id, payload):
    conn.execute(
        "INSERT INTO reports(request_id,client_id,created,payload) VALUES(?,?,?,?)",
        (request_id, client_id, now_iso(), json.dumps(payload, ensure_ascii=False)[:200000]),
    )
    count = conn.execute("SELECT COUNT(*) FROM reports").fetchone()[0]
    if count > REPORT_KEEP + 100:
        conn.execute(
            "DELETE FROM reports WHERE id IN (SELECT id FROM reports ORDER BY id DESC LIMIT -1 OFFSET ?)",
            (REPORT_KEEP,),
        )


def load_config():
    cfg = dict(DEFAULT_CONFIG)
    if os.path.exists(CONFIG_PATH):
        with open(CONFIG_PATH, "r", encoding="utf-8") as f:
            cfg.update(json.load(f))
    return cfg


CONFIG = load_config()
DB_PATH = CONFIG["db"]


def save_config():
    tmp = CONFIG_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(CONFIG, f, ensure_ascii=False, indent=2)
    os.replace(tmp, CONFIG_PATH)


def now_iso():
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def auto_approve_active():
    if CONFIG.get("auto_approve_enabled") is True:
        return True
    value = str(CONFIG.get("auto_approve_until") or "").strip()
    if not value:
        return False
    try:
        if value.endswith("Z"):
            value = value[:-1] + "+00:00"
        until = datetime.fromisoformat(value)
        if until.tzinfo is None:
            until = until.replace(tzinfo=timezone.utc)
        return datetime.now(timezone.utc) < until.astimezone(timezone.utc)
    except Exception:
        return False


def run_cmd(args, timeout=10):
    try:
        proc = subprocess.run(
            args,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
            text=True,
        )
        return (proc.stdout or "").strip()
    except Exception as e:
        return str(e)


def server_version():
    try:
        with open(os.path.join(BASE, "VERSION"), "r", encoding="utf-8") as f:
            return f.read().strip()[:40]
    except Exception:
        return ""


def _tls_info_raw():
    try:
        import tls_manager
        return tls_manager.info(BASE)
    except Exception:
        return {
            "managed": False,
            "current": {
                "id": "", "kind": "public", "host": "", "port": 443,
                "url": str(CONFIG.get("public_url") or ""), "cert_pin": "",
                "active": True, "current": True, "created": "", "hostname": "",
            },
            "generations": [],
        }


def tls_status():
    info = _tls_info_raw()
    counts = {}
    try:
        conn = db()
        for row in conn.execute("SELECT COALESCE(tls_gen,'') AS g, COUNT(*) AS n FROM clients WHERE status='active' GROUP BY COALESCE(tls_gen,'')").fetchall():
            counts[str(row["g"])] = int(row["n"])
        conn.close()
    except Exception:
        pass
    cur = info.get("current")
    if isinstance(cur, dict) and cur.get("id"):
        cur["clients"] = counts.get(str(cur.get("id")), 0)
    gens = []
    for g in info.get("generations") or []:
        if not isinstance(g, dict):
            continue
        g["clients"] = counts.get(str(g.get("id", "")), 0)
        gens.append(g)
    info["generations"] = gens
    return info


def tls_current_info():
    info = _tls_info_raw()
    cur = info.get("current") or {}
    return {
        "id": str(cur.get("id") or ""),
        "url": str(cur.get("url") or CONFIG.get("public_url") or ""),
        "cert_pin": str(cur.get("cert_pin") or ""),
    }


def req_tls_gen(handler):
    value = (handler.headers.get("X-KK-Tls-Gen", "") or "").strip()
    if value and re.fullmatch(r"[A-Za-z0-9_-]{1,32}", value):
        return value
    return ""


def maybe_retire_old_tls():
    try:
        import tls_manager
        with TLS_LOCK:
            state = tls_manager.load_state(BASE)
            if not state.get("managed"):
                return
            cur = tls_manager.current_gen(state)
            if not cur:
                return
            cur_id = str(cur.get("id"))
            counts = {}
            with LOCK:
                conn = db()
                for row in conn.execute("SELECT COALESCE(tls_gen,'') AS g, COUNT(*) AS n FROM clients WHERE status='active' GROUP BY COALESCE(tls_gen,'')").fetchall():
                    counts[str(row["g"])] = int(row["n"])
                conn.close()
            retire_ids = []
            for g in state.get("generations") or []:
                gid = str(g.get("id"))
                if g.get("active", True) and gid != cur_id and counts.get(gid, 0) == 0:
                    retire_ids.append(gid)
            if retire_ids:
                tls_manager.retire(BASE, "/etc/caddy/Caddyfile", retire_ids)
    except Exception as e:
        sys.stderr.write("tls retire skipped: %s\n" % e)


def server_status():
    host = run_cmd(["hostname"])
    cont_raw = run_cmd(["docker", "ps", "--format", "{{.Names}}={{.Status}}"])
    cont = next((line for line in cont_raw.splitlines() if CONFIG["container"] in line), "")
    peer_out = run_cmd(["docker", "exec", CONFIG["container"], "awg", "show", CONFIG["interface"]])
    peers = sum(1 for line in peer_out.splitlines() if line.strip().startswith("peer:"))
    awg = run_cmd(["docker", "exec", CONFIG["container"], "awg", "--version"])
    go = run_cmd(["docker", "exec", CONFIG["container"], "amneziawg-go", "--version"])
    version = ""
    try:
        with open(os.path.join(BASE, "VERSION"), "r", encoding="utf-8") as f:
            version = f.read().strip()[:40]
    except Exception:
        pass
    rules = 0
    try:
        with open(CONFIG["profile_template"], "r", encoding="utf-8") as f:
            in_rules = False
            for line in f:
                if line.strip() == "rules:":
                    in_rules = True
                    continue
                if in_rules:
                    if line and not line[0].isspace():
                        break
                    if line.strip().startswith("- "):
                        rules += 1
    except Exception:
        pass
    return {
        "ok": True,
        "hostname": host,
        "container": cont,
        "peers": str(peers),
        "awg": awg[:160],
        "go": go[:160],
        "auto_approve": auto_approve_active(),
        "auto_approve_until": "" if CONFIG.get("auto_approve_enabled") is True else str(CONFIG.get("auto_approve_until") or ""),
        "version": version,
        "profile_rules": rules,
        "public_url": str(CONFIG.get("public_url") or ""),
        "tls": tls_status(),
    }


def sha256(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def token():
    return secrets.token_urlsafe(32)


def db():
    conn = sqlite3.connect(DB_PATH, timeout=20)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    conn = db()
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS requests (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            machine_id TEXT,
            public_key TEXT NOT NULL,
            status TEXT NOT NULL,
            pending_hash TEXT NOT NULL,
            created TEXT NOT NULL,
            expires TEXT NOT NULL,
            slot INTEGER,
            ip TEXT,
            profile TEXT,
            device_hash TEXT,
            device_plain TEXT,
            approved_at TEXT,
            rejected_at TEXT
        );
        CREATE TABLE IF NOT EXISTS clients (
            id TEXT PRIMARY KEY,
            request_id TEXT NOT NULL,
            name TEXT NOT NULL,
            public_key TEXT NOT NULL,
            ip TEXT NOT NULL,
            slot INTEGER NOT NULL,
            status TEXT NOT NULL,
            created TEXT NOT NULL,
            last_seen TEXT
        );
        CREATE TABLE IF NOT EXISTS reports (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            request_id TEXT,
            client_id TEXT,
            created TEXT NOT NULL,
            payload TEXT NOT NULL
        );
        """
    )
    for table in ("requests", "clients"):
        cols = {row[1] for row in conn.execute("PRAGMA table_info(" + table + ")").fetchall()}
        if "tls_gen" not in cols:
            conn.execute("ALTER TABLE " + table + " ADD COLUMN tls_gen TEXT DEFAULT ''")
    conn.commit()
    conn.close()


def valid_public_key(value):
    try:
        raw = base64.b64decode(value, validate=True)
        return len(raw) == 32
    except Exception:
        return False


def read_admin_token():
    path = CONFIG["admin_token_file"]
    with open(path, "r", encoding="ascii") as f:
        return f.read().strip()


def admin_ok(handler):
    value = handler.headers.get("X-Admin-Token", "")
    try:
        expected = read_admin_token()
    except Exception:
        return False
    return bool(value) and hmac.compare_digest(value, expected)


def probe_url(url, timeout=8):
    started = time.monotonic()
    req = urllib.request.Request(url, headers={
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    }, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return {
                "http": int(getattr(resp, "status", 0) or 0),
                "time": round(time.monotonic() - started, 3),
                "error": "",
            }
    except urllib.error.HTTPError as e:
        return {
            "http": int(e.code),
            "time": round(time.monotonic() - started, 3),
            "error": "",
        }
    except Exception as e:
        return {
            "http": 0,
            "time": round(time.monotonic() - started, 3),
            "error": str(e)[:200],
        }


def format_probe(probe):
    if probe.get("http"):
        return "HTTP %d  %.3fs" % (probe["http"], probe["time"])
    return "error: " + (probe.get("error") or "no response")


def _public_ip(address):
    try:
        ip = ipaddress.ip_address(address.split("%", 1)[0])
    except ValueError:
        return False
    return not (ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_multicast or ip.is_reserved or ip.is_unspecified)


def valid_link(url):
    if not isinstance(url, str):
        return False
    try:
        parsed = urlparse(url.strip())
    except Exception:
        return False
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        return False
    try:
        infos = socket.getaddrinfo(parsed.hostname, parsed.port or (443 if parsed.scheme == "https" else 80), type=socket.SOCK_STREAM)
    except Exception:
        return False
    if not infos:
        return False
    return all(_public_ip(info[4][0]) for info in infos)


ROUTE_TARGETS = {
    "DIRECT": "DIRECT",
    "VPS": "ChatGPT-\u0428\u0432\u0435\u0446\u0438\u044f",
    "WARP": "WARP",
}
ROUTE_LABELS = {
    "DIRECT": "DIRECT",
    "VPS": "VPS",
    "WARP": "WARP",
    "CURRENT": "\u0422\u0415\u041a\u0423\u0429\u0418\u0419",
    "UNREACHABLE": "\u041d\u0415\u0422 \u0414\u041e\u0421\u0422\u0423\u041f\u0410",
}


def clean_probe(value):
    if not isinstance(value, dict):
        return None
    try:
        http_code = int(value.get("http") or 0)
    except Exception:
        http_code = 0
    try:
        elapsed = round(float(value.get("time") or 0), 3)
    except Exception:
        elapsed = 0.0
    error = str(value.get("error") or "")[:200]
    return {"http": http_code, "time": elapsed, "error": error}


def probe_reachable(probe):
    # Only a successful HTTP response (2xx/3xx) means the resource works on
    # this route. 4xx (e.g. 403 geo/anti-bot block) must not be treated as a
    # working DIRECT route.
    if not isinstance(probe, dict):
        return False
    code = int(probe.get("http") or 0)
    return 200 <= code < 400


def decide_route(probes, server_probe, url=""):
    if probe_reachable(probes.get("direct")):
        return "DIRECT"
    host = resource_domain(url) if url else ""
    proxy_ok = probe_reachable(probes.get("proxy"))
    if host.endswith(".com"):
        # Unknown *.com resources use the profile default WARP (MATCH,WARP):
        # if the current proxy probe (through WARP/default) works, keep it.
        # If WARP fails, fall back to VPS. The mihomo delay probe can report a
        # latency for HTTP 403, so trust the actual probe/current route first;
        # the server-side probe may also be blocked by anti-bot TLS checks, so
        # VPS is still selected as the .com fallback when WARP fails.
        if proxy_ok:
            return "CURRENT"
        return "VPS"
    if probe_reachable(server_probe):
        return "VPS"
    if probe_reachable(probes.get("warp")):
        return "WARP"
    if proxy_ok:
        return "CURRENT"
    return "UNREACHABLE"


def resource_domain(url):
    host = (urlparse(url).hostname or "").strip(".").lower()
    if host.startswith("www."):
        host = host[4:]
    return host


def build_resource_rule(url, route):
    target = ROUTE_TARGETS.get(route)
    host = resource_domain(url)
    if not target or not host:
        return None, host
    try:
        address = ipaddress.ip_address(host)
        suffix = "/128" if address.version == 6 else "/32"
        return "IP-CIDR," + host + suffix + "," + target + ",no-resolve", host
    except ValueError:
        return "DOMAIN-SUFFIX," + host + "," + target, host


def upsert_rule_line(text, rule):
    """Insert or update an explicit rule in the `rules:` list near the top.

    Returns (new_text, status) where status is added|updated|exists|no-rules.
    """
    bom = "\ufeff" if text.startswith("\ufeff") else ""
    body = text[1:] if bom else text
    newline = "\r\n" if "\r\n" in body else "\n"
    lines = body.splitlines()
    head = ",".join(rule.split(",")[:2]) + ","
    rules_idx = next((i for i, line in enumerate(lines) if line.strip() == "rules:"), None)
    if rules_idx is None:
        return text, "no-rules"
    first_rule_set = len(lines)
    for i in range(rules_idx + 1, len(lines)):
        s = lines[i].strip()
        if s.startswith("- ") and "RULE-SET," in s:
            first_rule_set = i
            break
    existing_idx = None
    for i, line in enumerate(lines):
        s = line.strip()
        if s.startswith("- " + head):
            existing_idx = i
            break
    updated = False
    if existing_idx is not None:
        current = lines[existing_idx].strip()[2:].strip()
        if current == rule and existing_idx < first_rule_set:
            return text, "exists"
        if existing_idx < first_rule_set:
            indent = lines[existing_idx][: len(lines[existing_idx]) - len(lines[existing_idx].lstrip())]
            lines[existing_idx] = indent + "- " + rule
            updated = True
        else:
            del lines[existing_idx]
            if existing_idx < rules_idx:
                rules_idx -= 1
            updated = True
    if not updated:
        anchor = next(
            (i for i, line in enumerate(lines)
             if line.strip().startswith("- ") and "DOMAIN-SUFFIX,models.dev," in line),
            None,
        )
        if anchor is None or anchor < rules_idx:
            insert_at = rules_idx + 1
            indent = "  "
        else:
            insert_at = anchor + 1
            line = lines[anchor]
            indent = line[: len(line) - len(line.lstrip())]
        lines.insert(insert_at, indent + "- " + rule)
    result = bom + newline.join(lines) + newline
    return result, ("updated" if updated else "added")


def apply_template_rule(rule):
    path = CONFIG.get("profile_template")
    if not path or not os.path.isfile(path):
        return "template-missing"
    with TEMPLATE_LOCK:
        try:
            with open(path, "r", encoding="utf-8", newline="") as f:
                text = f.read()
            new_text, status = upsert_rule_line(text, rule)
            if status == "no-rules":
                return status
            if new_text != text:
                backup = path + ".bak-rule-" + time.strftime("%Y%m%d-%H%M%S")
                try:
                    shutil.copy2(path, backup)
                except Exception:
                    pass
                tmp = path + ".tmp"
                with open(tmp, "w", encoding="utf-8", newline="") as f:
                    f.write(new_text)
                os.replace(tmp, path)
            return status
        except Exception as e:
            return "error: " + str(e)[:120]


def evaluate_link(url, probes):
    server_probe = probe_url(url)
    clean = {}
    for key in ("direct", "proxy", "warp"):
        clean[key] = clean_probe((probes or {}).get(key))
    route = decide_route(clean, server_probe, url)
    rule = None
    rule_status = "not-needed"
    if route in ROUTE_TARGETS:
        rule, _ = build_resource_rule(url, route)
        if rule:
            rule_status = apply_template_rule(rule)
    chosen = {
        "DIRECT": clean.get("direct"),
        "VPS": server_probe,
        "WARP": clean.get("warp"),
        "CURRENT": clean.get("proxy"),
    }.get(route) or server_probe
    host = resource_domain(url) if url else ""
    if host.endswith(".com") and route == "VPS" and not probe_reachable(server_probe):
        result = ROUTE_LABELS.get(route, route) + " \u00b7 \u0440\u0435\u0437\u0435\u0440\u0432 \u0434\u043b\u044f .com (WARP \u043d\u0435 \u043f\u0440\u043e\u0448\u0451\u043b)"
    else:
        result = ROUTE_LABELS.get(route, route) + " \u00b7 " + format_probe(chosen)
    if rule_status == "added":
        rule_message = "\u043f\u0440\u0430\u0432\u0438\u043b\u043e \u0434\u043e\u0431\u0430\u0432\u043b\u0435\u043d\u043e: " + rule
    elif rule_status == "updated":
        rule_message = "\u043f\u0440\u0430\u0432\u0438\u043b\u043e \u0438\u0437\u043c\u0435\u043d\u0435\u043d\u043e: " + rule
    elif rule_status == "exists":
        rule_message = "\u043f\u0440\u0430\u0432\u0438\u043b\u043e \u0443\u0436\u0435 \u0435\u0441\u0442\u044c: " + rule
    elif rule_status == "not-needed":
        if route == "CURRENT":
            rule_message = "\u0442\u0435\u043a\u0443\u0449\u0438\u0439 \u043c\u0430\u0440\u0448\u0440\u0443\u0442 \u0440\u0430\u0431\u043e\u0442\u0430\u0435\u0442 \u2014 \u043d\u043e\u0432\u043e\u0435 \u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0442\u0440\u0435\u0431\u0443\u0435\u0442\u0441\u044f"
        elif route == "UNREACHABLE":
            rule_message = "\u0440\u0430\u0431\u043e\u0447\u0438\u0439 \u043c\u0430\u0440\u0448\u0440\u0443\u0442 \u043d\u0435 \u043d\u0430\u0439\u0434\u0435\u043d \u2014 \u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0434\u043e\u0431\u0430\u0432\u043b\u0435\u043d\u043e"
        else:
            rule_message = "\u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0442\u0440\u0435\u0431\u0443\u0435\u0442\u0441\u044f"
    elif rule_status == "no-rules":
        rule_message = "\u043e\u0442\u043a\u0430\u0437: \u0432 \u0448\u0430\u0431\u043b\u043e\u043d\u0435 \u043f\u0440\u043e\u0444\u0438\u043b\u044f \u043d\u0435\u0442 \u0441\u0435\u043a\u0446\u0438\u0438 rules \u2014 \u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0434\u043e\u0431\u0430\u0432\u043b\u0435\u043d\u043e"
    elif rule_status == "template-missing":
        rule_message = "\u043e\u0442\u043a\u0430\u0437: \u0448\u0430\u0431\u043b\u043e\u043d \u043f\u0440\u043e\u0444\u0438\u043b\u044f \u043d\u0435 \u043d\u0430\u0439\u0434\u0435\u043d \u2014 \u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0434\u043e\u0431\u0430\u0432\u043b\u0435\u043d\u043e"
    elif rule_status.startswith("error"):
        rule_message = "\u043e\u0442\u043a\u0430\u0437: \u043e\u0448\u0438\u0431\u043a\u0430 \u0437\u0430\u043f\u0438\u0441\u0438 \u043f\u0440\u0430\u0432\u0438\u043b\u0430 (" + rule_status[6:].strip() + ")"
    else:
        rule_message = "\u043f\u0440\u0430\u0432\u0438\u043b\u043e \u043d\u0435 \u0434\u043e\u0431\u0430\u0432\u043b\u0435\u043d\u043e: " + str(rule_status)
    result += " \u00b7 " + rule_message
    return {
        "url": url,
        "route": route,
        "target": ROUTE_TARGETS.get(route, ""),
        "rule": rule or "",
        "rule_status": rule_status,
        "rule_message": rule_message,
        "server_check": server_probe,
        "probes": clean,
        "result": result,
        "http": chosen.get("http", 0),
        "time": chosen.get("time", 0),
        "error": chosen.get("error", ""),
    }


def request_auth(handler, row, pending=False):
    value = handler.headers.get("Authorization", "")
    if not value.startswith("Bearer "):
        return False
    supplied = value[7:].strip()
    if pending:
        return hmac.compare_digest(sha256(supplied), row["pending_hash"])
    return bool(row["device_hash"]) and hmac.compare_digest(sha256(supplied), row["device_hash"])


def read_conf():
    with open(CONFIG["wg_conf"], "r", encoding="utf-8") as f:
        return f.read()


def write_conf(text):
    tmp = CONFIG["wg_conf"] + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    os.replace(tmp, CONFIG["wg_conf"])


def backup_conf():
    path = CONFIG["wg_conf"] + ".bak-v2-" + time.strftime("%Y%m%d-%H%M%S")
    with open(CONFIG["wg_conf"], "rb") as src, open(path, "wb") as dst:
        dst.write(src.read())


def peer_blocks(text):
    return list(re.finditer(r"(?ms)^\[Peer\][ \t]*\r?\n(.*?)(?=^\[|\Z)", text))


def conf_has_key(text, public_key):
    for m in peer_blocks(text):
        if re.search(r"(?m)^\s*PublicKey\s*=\s*" + re.escape(public_key) + r"\s*$", m.group(1)):
            return True
    return False


def conf_has_ip(text, ip):
    return re.search(r"(?m)^\s*AllowedIPs\s*=.*\b" + re.escape(ip) + r"/32\b", text) is not None


def awg(args, timeout=20):
    proc = subprocess.run(
        ["docker", "exec", CONFIG["container"], "awg"] + args,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError((proc.stderr or proc.stdout).strip() or "awg failed")
    return proc.stdout


def add_peer(public_key, ip):
    backup_conf()
    text = read_conf()
    if conf_has_key(text, public_key):
        raise RuntimeError("public key already exists")
    if conf_has_ip(text, ip):
        raise RuntimeError("IP already exists")
    new_text = text.rstrip() + "\n\n[Peer]\nPublicKey = " + public_key + "\nAllowedIPs = " + ip + "/32\n"
    write_conf(new_text)
    try:
        awg(["set", CONFIG["interface"], "peer", public_key, "allowed-ips", ip + "/32"])
        awg(["show", CONFIG["interface"]])
    except Exception:
        write_conf(text)
        raise


def remove_peer(public_key):
    backup_conf()
    text = read_conf()
    target = None
    for m in peer_blocks(text):
        if re.search(r"(?m)^\s*PublicKey\s*=\s*" + re.escape(public_key) + r"\s*$", m.group(1)):
            target = m
            break
    if not target:
        raise RuntimeError("peer not found")
    new_text = text[:target.start()] + text[target.end():]
    write_conf(new_text)
    try:
        awg(["set", CONFIG["interface"], "peer", public_key, "remove"])
        awg(["show", CONFIG["interface"]])
    except Exception:
        write_conf(text)
        raise


def profile_for(ip):
    with open(CONFIG["profile_template"], "r", encoding="utf-8") as f:
        text = f.read()
    text = text.replace("__KK_WG_IP__", ip + "/24")
    text = text.replace("__KK_ENDPOINT_HOST__", str(CONFIG.get("endpoint_host") or "46.226.165.226"))
    text = text.replace("__KK_ENDPOINT_PORT__", str(CONFIG.get("endpoint_port") or 51821))
    text = text.replace("__KK_SERVER_PUBLIC_KEY__", CONFIG["server_public_key"])
    for key, placeholder in (
        ("warp_private_key", "__KK_WARP_PRIVATE_KEY__"),
        ("warp_public_key", "__KK_WARP_PUBLIC_KEY__"),
    ):
        value = str(CONFIG.get(key, "")).strip()
        if placeholder in text and not value:
            raise RuntimeError("missing config value: " + key)
        if value:
            text = text.replace(placeholder, value)
    return text


def slot_ip(slot):
    return "10.8.2." + str(int(slot))


def used_slots(conn):
    rows = conn.execute("SELECT slot FROM clients WHERE status = 'active'").fetchall()
    return {int(r["slot"]) for r in rows}


def conf_used_slots():
    text = read_conf()
    used = set()
    for m in re.finditer(r"(?m)^\s*AllowedIPs\s*=.*?10\.8\.2\.(\d+)/32", text):
        used.add(int(m.group(1)))
    return used


def allocate_slot(conn, requested):
    used = used_slots(conn)
    try:
        used |= conf_used_slots()
    except Exception:
        pass
    allowed = [int(x) for x in CONFIG["allowed_slots"]]
    reserved = {int(x) for x in CONFIG.get("reserved_slots", [])}
    if requested is not None:
        slot = int(requested)
        if slot not in allowed:
            raise RuntimeError("slot is not allowed")
        if slot == 2:
            raise RuntimeError("slot 2 is reserved for the server (10.8.2.2)")
        if slot in used:
            raise RuntimeError("slot is already used")
        return slot
    for slot in sorted(allowed):
        if slot in reserved:
            continue
        if slot not in used:
            return slot
    raise RuntimeError("no free slots")


def approve_request_locked(conn, row, requested_slot=None):
    """Approve a pending request; caller holds LOCK and owns conn."""
    slot = allocate_slot(conn, requested_slot)
    ip = slot_ip(slot)
    profile = profile_for(ip)
    add_peer(row["public_key"], ip)
    try:
        device = token()
        now = now_iso()
        conn.execute(
            "UPDATE requests SET status='approved', slot=?, ip=?, profile=?, device_hash=?, device_plain=?, approved_at=? WHERE id=?",
            (slot, ip, profile, sha256(device), device, now, row["id"]),
        )
        cid = "client_" + secrets.token_hex(8)
        gen = ""
        try:
            gen = str(row["tls_gen"] or "")
        except Exception:
            gen = ""
        if not gen:
            gen = str(tls_current_info().get("id") or "")
        conn.execute(
            "INSERT INTO clients(id,request_id,name,public_key,ip,slot,status,created,tls_gen) VALUES(?,?,?,?,?,?,?,?,?)",
            (cid, row["id"], row["name"], row["public_key"], ip, slot, "active", now, gen),
        )
        conn.commit()
        return {"status": "approved", "client_id": cid, "ip": ip, "slot": slot}
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        try:
            remove_peer(row["public_key"])
        except Exception:
            pass
        raise


def decode_join_token(token):
    """Share token: urlsafe-base64 of server_url|pin|name (name optional)."""
    try:
        text = str(token or "").strip().strip("/")
        if not text or len(text) > 1024:
            return None
        pad = "=" * (-len(text) % 4)
        raw = base64.urlsafe_b64decode((text + pad).encode("ascii")).decode("utf-8")
        parts = raw.split("|", 2)
        url = parts[0].strip().rstrip("/")
        pin = parts[1].strip().lower() if len(parts) > 1 else ""
        name = parts[2].strip()[:80] if len(parts) > 2 else ""
        u = urlparse(url)
        if u.scheme not in ("http", "https") or not u.netloc:
            return None
        if pin and not re.fullmatch(r"[0-9a-f]{64}", pin):
            return None
        return {"id": "", "url": url, "cert_pin": pin, "name": name}
    except Exception:
        return None


class Handler(BaseHTTPRequestHandler):
    server_version = "KiberkitControl/1"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s - %s\n" % (self.client_address[0], fmt % args))

    def send_json(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        # Body is read once per request and cached so that keep-alive connections
        # from Caddy never see leftover request bytes after a handler that does
        # not inspect the body (route_post drains it at the very start).
        if hasattr(self, "_json_cache"):
            return self._json_cache
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length < 1 or length > 1024 * 1024:
                self._json_cache = None
                if length > 1024 * 1024:
                    self.close_connection = True
                return None
            raw = self.rfile.read(length)
            self._json_cache = json.loads(raw.decode("utf-8")) if raw else None
            return self._json_cache
        except Exception:
            self._json_cache = None
            return None

    def do_POST(self):
        # One handler instance serves multiple keep-alive requests, so the
        # parsed-body cache must be reset for every new POST.
        self.__dict__.pop("_json_cache", None)
        try:
            self.route_post()
        except Exception as e:
            self.send_json(500, {"error": str(e)})

    def do_GET(self):
        try:
            self.route_get()
        except Exception as e:
            self.send_json(500, {"error": str(e)})

    def _download_target(self, kind):
        base = str(CONFIG.get("download_base_url") or os.environ.get("KK_DOWNLOAD_BASE") or "https://kiberkit.duckdns.org/downloads").rstrip("/")
        if kind == "android":
            return base + "/kiberkit-android.apk"
        if kind == "windows":
            return base + "/kiberkit-setup.exe"
        return base + "/kiberkit-server.zip"

    def send_redirect(self, location):
        self.send_response(302)
        self.send_header("Location", location)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def send_join_page(self, target=None, token=None):
        cur = target or tls_current_info()
        url = str(cur.get("url") or "").rstrip("/")
        pin = str(cur.get("cert_pin") or "")
        name = str(cur.get("name") or CONFIG.get("server_name") or "Киберкит Сервер")
        if token:
            win_dl = "https://kiberkit.duckdns.org/join/%s/windows" % token
            android_dl = "https://kiberkit.duckdns.org/join/%s/android" % token
        else:
            win_dl = "/join/windows"
            android_dl = "/join/android"
        enroll_parts = ["kiberkit://enroll?server=" + quote(url, safe="")]
        if pin:
            enroll_parts.append("pin=" + quote(pin, safe=""))
        enroll_parts.append("name=" + quote(name, safe=""))
        link = "&".join(enroll_parts)
        cert_note = (
            "Сертификат самоподписанный — браузер может показать предупреждение. "
            "Приложение Киберкит проверяет отпечаток сертификата автоматически."
            if pin
            else "Сервер использует обычный HTTPS-сертификат."
        )
        page = """<!doctype html>
<html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>%s — подключение</title>
<style>body{font-family:system-ui,sans-serif;background:#201D1D;color:#FDFCFC;margin:0;padding:24px;line-height:1.5}
.box{max-width:520px;margin:0 auto;background:#262222;border:1px solid #3D3838;border-radius:8px;padding:20px}
a.btn{display:block;text-align:center;background:#007AFF;color:#fff;text-decoration:none;padding:12px;border-radius:6px;margin:12px 0;font-weight:600}
a.sec{background:#302C2C;border:1px solid #3D3838}code{word-break:break-all;color:#9A9898;font-size:12px}
.small{color:#9A9898;font-size:13px}b{color:#FDFCFC}</style></head><body><div class="box">
<h2>%s</h2><p>Сервер: <code>%s</code></p>
<p class="small">%s</p>
<p class="small">Ссылка сама начнёт скачивание клиента для вашего устройства. Если браузер его заблокировал — нажмите кнопку ниже.</p>
<a class="btn" href="%s">Скачать для Windows (.exe)</a>
<a class="btn" href="%s">Скачать для Android (.apk)</a>
<p class="small">Windows: установщик уже настроен на этот сервер — после запуска клиент сразу отправит заявку сюда. Android: установите APK и нажмите «Открыть в Киберкит».</p>
<a class="btn sec" href="%s">Открыть в Киберкит (после установки)</a>
<p class="small">Отпечаток сертификата: <code>%s</code></p>
</div>
<script>
(function(){
  var ua = navigator.userAgent || "";
  var src = /Android/i.test(ua) ? "%s" : (/Windows/i.test(ua) ? "%s" : "");
  if (!src) return;
  try { var f = document.createElement("iframe"); f.style.display = "none"; f.src = src; document.body.appendChild(f); } catch (e) {}
})();
</script>
</body></html>""" % (
            html_escape(name), html_escape(name), html_escape(url), html_escape(cert_note),
            html_escape(win_dl, quote=True), html_escape(android_dl, quote=True),
            html_escape(link, quote=True), html_escape(pin),
            html_escape(android_dl, quote=True), html_escape(win_dl, quote=True)
        )
        body = page.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _configured_windows_installer(self, token, target):
        try:
            u = urlparse(str(target.get("url") or ""))
            host = (u.hostname or "").lower()
            if u.scheme != "https" or not re.fullmatch(r"[a-z0-9.-]{1,100}", host):
                return None
            port = u.port or 443
            pin = str(target.get("cert_pin") or "").lower()
            if pin and not re.fullmatch(r"[0-9a-f]{64}", pin):
                return None
            fname = "kiberkit-setup-%s_%d_%s.exe" % (host, int(port), pin)
            base_dir = str(CONFIG.get("downloads_dir") or os.environ.get("KK_DOWNLOADS_DIR") or "/var/www/kit/downloads")
            src = os.path.join(base_dir, "kiberkit-setup.exe")
            if not os.path.isfile(src):
                return None
            invdir = os.path.join(base_dir, "invites")
            os.makedirs(invdir, exist_ok=True)
            dst = os.path.join(invdir, fname)
            if (not os.path.isfile(dst) or os.path.getsize(dst) != os.path.getsize(src)
                    or os.path.getmtime(src) > os.path.getmtime(dst)):
                tmp = dst + ".tmp"
                shutil.copyfile(src, tmp)
                os.replace(tmp, dst)
                try:
                    os.chmod(invdir, 0o755)
                    os.chmod(dst, 0o644)
                except Exception:
                    pass
            base = str(CONFIG.get("download_base_url") or os.environ.get("KK_DOWNLOAD_BASE") or "https://kiberkit.duckdns.org/downloads").rstrip("/")
            return base + "/invites/" + fname
        except Exception:
            return None

    def send_download(self, kind=None, token=None, target=None, path="/join/download"):
        ua = (self.headers.get("User-Agent", "") or "").lower()
        if kind is None:
            if path in ("/join/windows", "/join/windows/"):
                kind = "windows"
            elif path in ("/join/android", "/join/android/"):
                kind = "android"
            elif "android" in ua:
                kind = "android"
            elif "windows" in ua:
                kind = "windows"
        if kind == "windows" and token and target:
            cfg_url = self._configured_windows_installer(token, target)
            if cfg_url:
                self.send_redirect(cfg_url)
                return
            # Second VPS may not host downloads: bounce to the public site.
            self.send_redirect("https://kiberkit.duckdns.org/join/%s/windows" % token)
            return
        if kind == "windows":
            self.send_redirect(self._download_target("windows"))
            return
        if kind == "android":
            self.send_redirect(self._download_target("android"))
            return
        self.send_redirect("/join")

    def client_profile(self):
        """Return the current template profile for an active device when it changed."""
        if not rate_allow(self, "profile", CONFIG.get("rate_limit_per_minute", 120)):
            self.send_json(429, {"error": "too many requests"})
            return
        body = self.read_json()
        if not isinstance(body, dict):
            body = {}
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            self.send_json(401, {"error": "missing token"})
            return
        supplied = auth[7:].strip()
        if not supplied:
            self.send_json(401, {"error": "missing token"})
            return
        current = str(body.get("profile_sha256") or "").strip().lower()
        if current and not re.fullmatch(r"[0-9a-f]{64}", current):
            self.send_json(400, {"error": "invalid profile_sha256"})
            return
        supplied_hash = sha256(supplied)
        with LOCK:
            conn = db()
            hit = None
            for c in conn.execute(
                "SELECT c.*, r.device_hash AS dh, r.ip AS request_ip "
                "FROM clients c JOIN requests r ON r.id=c.request_id WHERE c.status='active'"
            ).fetchall():
                if c["dh"] and hmac.compare_digest(supplied_hash, c["dh"]):
                    hit = c
                    break
            if hit is None:
                conn.close()
                self.send_json(401, {"error": "unknown token"})
                return
            ip = str(hit["request_ip"] or hit["ip"] or "").strip()
            conn.close()
        if not ip:
            self.send_json(409, {"error": "client has no ip"})
            return
        try:
            with TEMPLATE_LOCK:
                profile = profile_for(ip)
        except Exception as e:
            self.send_json(500, {"error": str(e)})
            return
        digest = hashlib.sha256(profile.encode("utf-8")).hexdigest()
        if current == digest:
            self.send_json(200, {"ok": True, "profile_sha256": digest, "changed": False})
            return
        self.send_json(200, {
            "ok": True,
            "profile_sha256": digest,
            "changed": True,
            "profile": profile,
        })

    def client_checkin(self):
        self.read_json()
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            self.send_json(401, {"error": "missing token"})
            return
        supplied_hash = sha256(auth[7:].strip())
        gen = req_tls_gen(self)
        with LOCK:
            conn = db()
            hit = None
            for c in conn.execute(
                "SELECT c.*, r.device_hash AS dh FROM clients c JOIN requests r ON r.id=c.request_id WHERE c.status='active'"
            ).fetchall():
                if c["dh"] and hmac.compare_digest(supplied_hash, c["dh"]):
                    hit = c
                    break
            if hit is None:
                conn.close()
                self.send_json(401, {"error": "unknown token"})
                return
            if gen:
                conn.execute("UPDATE clients SET last_seen=?, tls_gen=? WHERE id=?", (now_iso(), gen, hit["id"]))
            else:
                conn.execute("UPDATE clients SET last_seen=? WHERE id=?", (now_iso(), hit["id"]))
            conn.commit()
            conn.close()
        maybe_retire_old_tls()
        self.send_json(200, {"ok": True, "tls": {"current": tls_current_info()}})

    def admin_tls_rotate(self):
        if not admin_ok(self):
            self.send_json(401, {"error": "admin token required"})
            return
        try:
            with TLS_LOCK:
                import tls_manager
                state = tls_manager.load_state(BASE)
                cur = tls_manager.current_gen(state)
                if cur:
                    with LOCK:
                        conn = db()
                        conn.execute(
                            "UPDATE clients SET tls_gen=? WHERE status='active' AND (tls_gen IS NULL OR tls_gen='')",
                            (str(cur.get("id")),),
                        )
                        conn.commit()
                        conn.close()
                new_state = tls_manager.rotate(BASE, "/etc/caddy/Caddyfile")
                new_cur = tls_manager.current_gen(new_state) or {}
                CONFIG["public_url"] = str(new_cur.get("url") or CONFIG.get("public_url") or "")
        except Exception as e:
            self.send_json(409, {"error": str(e)})
            return
        # Do not stop the old generation (which may be serving this very HTTP
        # request) before the response is flushed; retire it shortly after.
        status = server_status()
        self.send_json(200, status)
        timer = threading.Timer(2.0, maybe_retire_old_tls)
        timer.daemon = True
        timer.start()

    def route_post(self):
        # Always consume the request body up front (cached by read_json), even
        # for actions that ignore it; otherwise a keep-alive upstream connection
        # would start the next request with leftover "{}" bytes.
        self.read_json()
        path = self.path.split("?", 1)[0]
        if path == "/api/v2/request":
            if not rate_allow(self, "register", CONFIG.get("rate_limit_register_per_minute", 12)):
                self.send_json(429, {"error": "too many requests"})
                return
            body = self.read_json() or {}
            name = str(body.get("name", "")).strip()[:64]
            machine = str(body.get("machine_id", "")).strip()[:128]
            public_key = str(body.get("public_key", "")).strip()
            if not name or not valid_public_key(public_key):
                self.send_json(400, {"error": "name and valid public_key are required"})
                return
            with LOCK:
                conn = db()
                expire_pending(conn)
                conn.commit()
                dup = conn.execute("SELECT id FROM clients WHERE public_key=? AND status='active'", (public_key,)).fetchone()
                if dup:
                    conn.close()
                    self.send_json(409, {"error": "public key already active"})
                    return
                rid = "req_" + secrets.token_hex(8)
                pending = token()
                created = now_iso()
                expires = datetime.fromtimestamp(time.time() + int(CONFIG["request_ttl_seconds"]), timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
                conn.execute(
                    "INSERT INTO requests(id,name,machine_id,public_key,status,pending_hash,created,expires,tls_gen) VALUES(?,?,?,?,?,?,?,?,?)",
                    (rid, name, machine, public_key, "pending", sha256(pending), created, expires, req_tls_gen(self)),
                )
                conn.commit()
                status = "pending"
                if auto_approve_active():
                    pending_row = conn.execute("SELECT * FROM requests WHERE id=?", (rid,)).fetchone()
                    try:
                        approve_request_locked(conn, pending_row, None)
                        status = "approved"
                    except Exception as e:
                        try:
                            conn.rollback()
                        except Exception:
                            pass
                        sys.stderr.write("auto-approve failed for %s: %s\n" % (rid, e))
                conn.close()
            # Always answer "pending": clients poll GET /api/v2/request/<id>
            # to download the profile and device token, even when the request
            # was already auto-approved on the server.
            body = {"request_id": rid, "pending_token": pending, "status": "pending", "expires_at": expires}
            if status == "approved":
                body["auto_approved"] = True
            self.send_json(201, body)
            return
        if path == "/api/v2/admin/auto-approve":
            if not admin_ok(self):
                self.send_json(401, {"error": "admin token required"})
                return
            body = self.read_json() or {}
            if not isinstance(body, dict) or not isinstance(body.get("enabled"), bool):
                self.send_json(400, {"error": "enabled must be boolean"})
                return
            enabled = body["enabled"]
            with LOCK:
                CONFIG["auto_approve_enabled"] = enabled
                CONFIG["auto_approve_until"] = ""
                save_config()
            self.send_json(200, server_status())
            return
        m = re.match(r"^/api/v2/admin/requests/([A-Za-z0-9_]+)/(approve|reject|reprofile)$", path)
        if m:
            self.admin_action(m.group(1), m.group(2))
            return
        m = re.match(r"^/api/v2/admin/clients/([A-Za-z0-9_]+)/revoke$", path)
        if m:
            self.admin_revoke(m.group(1))
            return
        if path == "/api/v2/admin/report":
            if not admin_ok(self):
                self.send_json(401, {"error": "admin token required"})
                return
            if not rate_allow(self, "admin-report", CONFIG.get("rate_limit_per_minute", 120)):
                self.send_json(429, {"error": "too many requests"})
                return
            body = self.read_json()
            if not isinstance(body, dict):
                self.send_json(400, {"error": "invalid json"})
                return
            url = body.get("url")
            if not valid_link(url):
                self.send_json(400, {"error": "only http(s) URLs are allowed"})
                return
            url = url.strip()
            probes_in = body.get("probes") if isinstance(body.get("probes"), dict) else body
            verdict = evaluate_link(url, probes_in)
            payload = {
                "url": url,
                "route": "admin-link",
                "kind": "admin-link",
                "client_version": str(body.get("client_version") or "admin")[:64],
                "server_check": verdict["server_check"],
                "probes": verdict["probes"],
                "working_route": verdict["route"],
                "target": verdict["target"],
                "rule": verdict["rule"],
                "rule_status": verdict["rule_status"],
                "rule_message": verdict["rule_message"],
                "summary": {"result": verdict["result"]},
            }
            with LOCK:
                conn = db()
                insert_report(conn, None, "admin", payload)
                conn.commit()
                conn.close()
            self.send_json(200, {
                "ok": True,
                "url": url,
                "http": verdict["http"],
                "time": verdict["time"],
                "error": verdict["error"],
                "result": verdict["result"],
                "route": verdict["route"],
                "target": verdict["target"],
                "rule": verdict["rule"],
                "rule_status": verdict["rule_status"],
                "rule_message": verdict["rule_message"],
                "server_check": verdict["server_check"],
            })
            return
        if path == "/api/v2/client/checkin":
            self.client_checkin()
            return
        if path == "/api/v2/client/profile":
            self.client_profile()
            return
        if path == "/api/v2/admin/tls/rotate":
            self.admin_tls_rotate()
            return
        if path == "/api/v2/admin/clients/import":
            self.admin_import()
            return
        if path == "/api/v2/state":
            if not rate_allow(self, "state", CONFIG.get("rate_limit_per_minute", 120)):
                self.send_json(429, {"error": "too many requests"})
                return
            body = self.read_json() or {}
            auth = self.headers.get("Authorization", "")
            if not auth.startswith("Bearer "):
                self.send_json(401, {"error": "missing token"})
                return
            supplied = auth[7:].strip()
            with LOCK:
                conn = db()
                rows = conn.execute("SELECT c.id, c.status, r.device_hash AS dh FROM clients c JOIN requests r ON r.id=c.request_id WHERE c.status='active'").fetchall()
                hit = None
                for r in rows:
                    if r["dh"] and hmac.compare_digest(sha256(supplied), r["dh"]):
                        hit = r
                        break
                if not hit:
                    conn.close()
                    self.send_json(401, {"error": "unknown token"})
                    return
                gen = req_tls_gen(self)
                if gen:
                    conn.execute("UPDATE clients SET last_seen=?, tls_gen=? WHERE id=?", (now_iso(), gen, hit["id"]))
                else:
                    conn.execute("UPDATE clients SET last_seen=? WHERE id=?", (now_iso(), hit["id"]))
                conn.commit()
                conn.close()
            maybe_retire_old_tls()
            self.send_json(200, {"ok": True})
            return
        if path == "/api/v2/report":
            if not rate_allow(self, "report", CONFIG.get("rate_limit_per_minute", 120)):
                self.send_json(429, {"error": "too many requests"})
                return
            body = self.read_json()
            if not isinstance(body, dict):
                self.send_json(400, {"error": "invalid json"})
                return
            auth = self.headers.get("Authorization", "")
            if not auth.startswith("Bearer "):
                self.send_json(401, {"error": "missing token"})
                return
            supplied = auth[7:].strip()
            is_link = body.get("route") == "client-link"
            if is_link and not valid_link(body.get("url")):
                self.send_json(400, {"error": "only http(s) URLs are allowed"})
                return
            supplied_hash = sha256(supplied)
            with LOCK:
                conn = db()
                expire_pending(conn)
                client = None
                for c in conn.execute(
                    "SELECT c.*, r.device_hash AS dh FROM clients c JOIN requests r ON r.id=c.request_id WHERE c.status='active'"
                ).fetchall():
                    if c["dh"] and hmac.compare_digest(supplied_hash, c["dh"]):
                        client = c
                        break
                pending_row = conn.execute(
                    "SELECT * FROM requests WHERE pending_hash=?", (supplied_hash,)
                ).fetchone()
                pending_ok = bool(
                    pending_row
                    and pending_row["status"] == "pending"
                    and hmac.compare_digest(supplied_hash, pending_row["pending_hash"])
                    and not request_expired(pending_row)
                )
                if client is None and not pending_ok:
                    conn.commit()
                    conn.close()
                    self.send_json(401, {"error": "unknown token"})
                    return
                request_id = client["request_id"] if client is not None else pending_row["id"]
                seen_id = client["id"] if client is not None else None
                device_ok = client is not None
                conn.commit()
                conn.close()
            if is_link and not device_ok:
                self.send_json(403, {"error": "active device token required"})
                return
            response = {"ok": True}
            if is_link:
                url = body["url"].strip()
                probes_in = body.get("probes") if isinstance(body.get("probes"), dict) else body
                verdict = evaluate_link(url, probes_in)
                body["url"] = url
                body["server_check"] = verdict["server_check"]
                body["probes"] = verdict["probes"]
                body["working_route"] = verdict["route"]
                body["target"] = verdict["target"]
                body["rule"] = verdict["rule"]
                body["rule_status"] = verdict["rule_status"]
                body["rule_message"] = verdict["rule_message"]
                body["summary"] = {"result": verdict["result"]}
                body.setdefault("kind", "client-link")
                for key in ("http", "time", "error", "result", "route", "target", "rule", "rule_status", "rule_message", "server_check"):
                    response[key] = verdict[key]
            with LOCK:
                conn = db()
                insert_report(conn, request_id, seen_id, body)
                gen = req_tls_gen(self)
                if seen_id:
                    if gen:
                        conn.execute("UPDATE clients SET last_seen=?, tls_gen=? WHERE id=?", (now_iso(), gen, seen_id))
                    else:
                        conn.execute("UPDATE clients SET last_seen=? WHERE id=?", (now_iso(), seen_id))
                conn.commit()
                conn.close()
            maybe_retire_old_tls()
            self.send_json(200, response)
            return
        self.send_json(404, {"error": "not found"})

    def route_get(self):
        path = self.path.split("?", 1)[0]
        if path.startswith("/api/v2/admin/"):
            self.admin_get(path)
            return
        if path == "/api/v2/info":
            if not rate_allow(self, "info", CONFIG.get("rate_limit_per_minute", 120)):
                self.send_json(429, {"error": "too many requests"})
                return
            self.send_json(200, {
                "ok": True,
                "product": "Kiberkit",
                "name": str(CONFIG.get("server_name") or "Киберкит Сервер"),
                "version": server_version(),
                "public_url": str(CONFIG.get("public_url") or ""),
                "tls": {"current": tls_current_info()},
            })
            return
        if path in ("/join/download", "/join/download/", "/join/windows", "/join/android"):
            self.send_download(path=path)
            return
        if path in ("/join", "/join/"):
            self.send_join_page()
            return
        m_join_dl = re.match(r"^/join/([A-Za-z0-9_-]+)/(windows|android)$", path)
        if m_join_dl:
            token = m_join_dl.group(1)
            target = decode_join_token(token)
            if target is None:
                self.send_json(404, {"error": "invalid or expired invitation link"})
                return
            self.send_download(kind=m_join_dl.group(2), token=token, target=target)
            return
        m_join = re.match(r"^/join/([A-Za-z0-9_-]+)$", path)
        if m_join:
            token = m_join.group(1)
            target = decode_join_token(token)
            if target is None:
                self.send_json(404, {"error": "invalid or expired invitation link"})
                return
            self.send_join_page(target, token)
            return
        if path.startswith("/api/v2/request/") and not rate_allow(self, "poll", CONFIG.get("rate_limit_per_minute", 120)):
            self.send_json(429, {"error": "too many requests"})
            return
        m = re.match(r"^/api/v2/request/([A-Za-z0-9_]+)$", path)
        if not m:
            self.send_json(404, {"error": "not found"})
            return
        rid = m.group(1)
        with LOCK:
            conn = db()
            row = conn.execute("SELECT * FROM requests WHERE id=?", (rid,)).fetchone()
            if not row:
                conn.close()
                self.send_json(404, {"error": "not found"})
                return
            if not request_auth(self, row, pending=True) and not request_auth(self, row, pending=False):
                conn.close()
                self.send_json(401, {"error": "unknown token"})
                return
            if row["status"] == "pending" and request_expired(row):
                conn.execute("UPDATE requests SET status='expired', rejected_at=? WHERE id=?", (now_iso(), rid))
                conn.commit()
                conn.close()
                self.send_json(200, {"status": "expired"})
                return
            if row["status"] == "approved" and row["profile"]:
                cur = tls_current_info()
                body = {"status": "approved", "profile_id": "profile-" + rid, "profile": row["profile"],
                        "control_url": cur.get("url") or str(CONFIG.get("public_url") or ""),
                        "cert_pin": cur.get("cert_pin") or "", "tls_generation": cur.get("id") or ""}
                if row["device_plain"]:
                    body["device_token"] = row["device_plain"]
                conn.close()
                self.send_json(200, body)
                return
            conn.close()
        self.send_json(200, {"status": row["status"]})

    def admin_get(self, path):
        if not admin_ok(self):
            self.send_json(401, {"error": "admin token required"})
            return
        if path == "/api/v2/admin/status":
            self.send_json(200, server_status())
            return
        conn = db()
        expire_pending(conn)
        conn.commit()
        if path == "/api/v2/admin/requests":
            rows = conn.execute("SELECT id,name,machine_id,public_key,status,created,expires,slot,ip,approved_at,rejected_at FROM requests ORDER BY created DESC LIMIT 200").fetchall()
            conn.close()
            self.send_json(200, {"requests": [dict(r) for r in rows]})
            return
        m = re.match(r"^/api/v2/admin/clients/([A-Za-z0-9_]+)/export$", path)
        if m:
            row = conn.execute(
                "SELECT c.*, r.machine_id AS machine_id FROM clients c LEFT JOIN requests r ON r.id=c.request_id WHERE c.id=?",
                (m.group(1),),
            ).fetchone()
            conn.close()
            if not row:
                self.send_json(404, {"error": "client not found"})
                return
            if row["status"] != "active":
                self.send_json(409, {"error": "client is not active"})
                return
            self.send_json(200, {
                "schema": 1,
                "client_id": row["id"],
                "request_id": row["request_id"],
                "name": row["name"],
                "machine_id": row["machine_id"] or "",
                "public_key": row["public_key"],
                "slot": row["slot"],
                "ip": row["ip"],
                "created": row["created"],
            })
            return
        if path == "/api/v2/admin/clients":
            rows = conn.execute("SELECT id,request_id,name,public_key,ip,slot,status,created,last_seen FROM clients ORDER BY slot").fetchall()
            conn.close()
            out = [dict(r) for r in rows]
            active_slots = {int(r["slot"]) for r in out if r.get("slot") is not None and r.get("status") == "active"}
            for slot in sorted({int(x) for x in CONFIG.get("reserved_slots", [])}):
                if slot in active_slots:
                    continue
                out.append({
                    "id": "",
                    "request_id": None,
                    "name": "\u0421\u0415\u0420\u0412\u0415\u0420" if slot == 2 else "\u0420\u0415\u0417\u0415\u0420\u0412 (\u0430\u0434\u043c\u0438\u043d/\u0442\u0435\u0441\u0442\u044b)",
                    "public_key": None,
                    "ip": slot_ip(slot),
                    "slot": slot,
                    "status": "\u0437\u0430\u043d\u044f\u0442\u043e",
                    "created": "",
                    "last_seen": "",
                })
            out.sort(key=lambda r: int(r["slot"]) if r.get("slot") is not None else 9999)
            self.send_json(200, {"clients": out})
            return
        if path == "/api/v2/admin/reports":
            rows = conn.execute("SELECT id,request_id,client_id,created,payload FROM reports ORDER BY id DESC LIMIT 200").fetchall()
            conn.close()
            out = []
            for r in rows:
                item = dict(r)
                try:
                    item["payload"] = json.loads(item["payload"])
                except Exception:
                    pass
                out.append(item)
            self.send_json(200, {"reports": out})
            return
        conn.close()
        self.send_json(404, {"error": "not found"})

    def admin_action(self, rid, action):
        if not admin_ok(self):
            self.send_json(401, {"error": "admin token required"})
            return
        body = self.read_json() or {}
        with LOCK:
            conn = db()
            row = conn.execute("SELECT * FROM requests WHERE id=?", (rid,)).fetchone()
            if not row:
                conn.close()
                self.send_json(404, {"error": "request not found"})
                return
            if row["status"] != "pending" and action != "reprofile":
                conn.close()
                self.send_json(409, {"error": "request is not pending"})
                return
            if action == "reprofile":
                if row["status"] != "approved" or not row["ip"]:
                    conn.close()
                    self.send_json(409, {"error": "request is not approved"})
                    return
                profile = profile_for(row["ip"])
                conn.execute("UPDATE requests SET profile=? WHERE id=?", (profile, rid))
                conn.commit()
                conn.close()
                self.send_json(200, {"status": "reprofiled", "ip": row["ip"], "length": len(profile)})
                return
            if action == "reject":
                conn.execute("UPDATE requests SET status='rejected', rejected_at=? WHERE id=?", (now_iso(), rid))
                conn.commit()
                conn.close()
                self.send_json(200, {"status": "rejected"})
                return
            if request_expired(row):
                conn.execute("UPDATE requests SET status='expired', rejected_at=? WHERE id=?", (now_iso(), rid))
                conn.commit()
                conn.close()
                self.send_json(409, {"error": "request expired"})
                return
            try:
                result = approve_request_locked(conn, row, body.get("slot"))
                conn.close()
                self.send_json(200, result)
            except Exception as e:
                conn.close()
                self.send_json(400, {"error": str(e)})

    def admin_import(self):
        if not admin_ok(self):
            self.send_json(401, {"error": "admin token required"})
            return
        body = self.read_json()
        if not isinstance(body, dict):
            self.send_json(400, {"error": "invalid json"})
            return
        name = str(body.get("name", "")).strip()[:64]
        machine = str(body.get("machine_id", "")).strip()[:128]
        public_key = str(body.get("public_key", "")).strip()
        if not name or not valid_public_key(public_key):
            self.send_json(400, {"error": "name and valid public_key are required"})
            return
        requested = body.get("slot")
        if requested is not None:
            try:
                requested = int(requested)
            except Exception:
                self.send_json(400, {"error": "slot must be an integer"})
                return
        with LOCK:
            conn = db()
            dup = conn.execute("SELECT id FROM clients WHERE public_key=? AND status='active'", (public_key,)).fetchone()
            if dup:
                conn.close()
                self.send_json(409, {"error": "public key already active"})
                return
            added = False
            try:
                slot = allocate_slot(conn, requested)
                ip = slot_ip(slot)
                profile = profile_for(ip)
                add_peer(public_key, ip)
                added = True
                device = token()
                pending = token()
                now = now_iso()
                expires = datetime.fromtimestamp(time.time() + int(CONFIG["request_ttl_seconds"]), timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
                rid = "req_" + secrets.token_hex(8)
                cid = "client_" + secrets.token_hex(8)
                import_gen = req_tls_gen(self) or str(tls_current_info().get("id") or "")
                conn.execute(
                    "INSERT INTO requests(id,name,machine_id,public_key,status,pending_hash,created,expires,slot,ip,profile,device_hash,device_plain,approved_at,tls_gen) "
                    "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                    (rid, name, machine, public_key, "approved", sha256(pending), now, expires, slot, ip, profile, sha256(device), None, now, import_gen),
                )
                conn.execute(
                    "INSERT INTO clients(id,request_id,name,public_key,ip,slot,status,created,tls_gen) VALUES(?,?,?,?,?,?,?,?,?)",
                    (cid, rid, name, public_key, ip, slot, "active", now, import_gen),
                )
                conn.commit()
                conn.close()
            except Exception as e:
                try:
                    conn.rollback()
                except Exception:
                    pass
                conn.close()
                if added:
                    try:
                        remove_peer(public_key)
                    except Exception:
                        pass
                self.send_json(400, {"error": str(e)})
                return
            self.send_json(200, {
                "status": "approved",
                "client_id": cid,
                "request_id": rid,
                "slot": slot,
                "ip": ip,
                "profile": profile,
                "device_token": device,
                "control_url": str(CONFIG.get("public_url") or ""),
            })

    def admin_revoke(self, cid):
        if not admin_ok(self):
            self.send_json(401, {"error": "admin token required"})
            return
        try:
            self.read_json()
        except Exception:
            pass
        with LOCK:
            conn = db()
            row = conn.execute("SELECT * FROM clients WHERE id=?", (cid,)).fetchone()
            if not row:
                conn.close()
                self.send_json(404, {"error": "client not found"})
                return
            if row["status"] != "active":
                conn.close()
                self.send_json(409, {"error": "client is not active"})
                return
            try:
                try:
                    remove_peer(row["public_key"])
                except Exception as e:
                    if "peer not found" not in str(e).lower():
                        raise
                conn.execute("UPDATE clients SET status='revoked' WHERE id=?", (cid,))
                conn.execute("UPDATE requests SET status='revoked' WHERE id=?", (row["request_id"],))
                conn.commit()
                conn.close()
                self.send_json(200, {"status": "revoked"})
            except Exception as e:
                try:
                    conn.rollback()
                except Exception:
                    pass
                conn.close()
                self.send_json(400, {"error": str(e)})


def main():
    init_db()
    if not CONFIG["server_public_key"]:
        raise SystemExit("server_public_key is empty")
    if not os.path.exists(CONFIG["admin_token_file"]):
        raise SystemExit("admin token file not found")
    server = ThreadingHTTPServer((CONFIG["host"], int(CONFIG["port"])), Handler)
    sys.stderr.write("kiberkit control listening on %s:%s\n" % (CONFIG["host"], CONFIG["port"]))
    server.serve_forever()


if __name__ == "__main__":
    main()
