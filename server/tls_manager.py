#!/usr/bin/env python3
"""Self-signed TLS certificate generations for Kiberkit Server.

Each generation has its own self-signed certificate (IP/DNS SAN, 100 years)
and its own HTTPS port. Caddy cannot reliably select between two certificates
with the same SAN on different ports inside one process, so every active
generation runs as its own systemd service `kk-caddy-gen<id>.service` with a
single-site Caddyfile (`admin off`, unique port, certificate pinned by the
client). The system `caddy.service` is stopped/disabled while managed.
"""

import argparse
import copy
import glob
import hashlib
import ipaddress
import json
import os
import re
import shutil
import ssl
import subprocess
import sys
import time

ROUTES = (
    "/api/v2/admin/*",
    "/api/v2/request*",
    "/api/v2/state",
    "/api/v2/report",
    "/api/v2/info",
    "/api/v2/client/*",
    "/join*",
)


def _run(args, timeout=30):
    try:
        p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout, text=True)
        return p.returncode, (p.stdout or "").strip()
    except Exception as e:
        return 1, str(e)


def _read(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return f.read()
    except Exception:
        return default


def _read_json(path, default=None):
    text = _read(path)
    if text is None:
        return default
    try:
        return json.loads(text)
    except Exception:
        return default


def _write_text(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    os.replace(tmp, path)
    try:
        os.chmod(path, mode)
    except Exception:
        pass


def _write_json(path, data, mode=0o600):
    _write_text(path, json.dumps(data, ensure_ascii=False, indent=2), mode)


def state_path(base):
    return os.path.join(base, "tls", "state.json")


def load_state(base):
    data = _read_json(state_path(base), {}) or {}
    if not isinstance(data, dict):
        data = {}
    data.setdefault("managed", False)
    if not isinstance(data.get("generations"), list):
        data["generations"] = []
    if "next_port" not in data:
        data["next_port"] = 8444
    return data


def save_state(base, state):
    os.makedirs(os.path.join(base, "tls"), exist_ok=True)
    _write_json(state_path(base), state)


def current_gen(state):
    gens = state.get("generations") or []
    for g in gens:
        if g.get("active", True) and g.get("current"):
            return g
    for g in gens:
        if g.get("active", True):
            return g
    return None


def public_gen(gen, current_id=None):
    if not gen:
        return None
    cur = gen.get("current")
    if current_id is not None:
        cur = str(gen.get("id")) == str(current_id)
    return {
        "id": str(gen.get("id", "")),
        "kind": gen.get("kind", "self-signed"),
        "host": gen.get("host", ""),
        "port": int(gen.get("port") or 443),
        "url": gen.get("url", ""),
        "cert_pin": gen.get("cert_pin", ""),
        "active": bool(gen.get("active", True)),
        "current": bool(cur),
        "created": gen.get("created", ""),
        "hostname": gen.get("hostname", ""),
    }


def info(base):
    cfg = _read_json(os.path.join(base, "config.json"), {}) or {}
    state = load_state(base)
    if not state.get("managed"):
        url = str(cfg.get("public_url") or "").rstrip("/")
        return {
            "managed": False,
            "current": {
                "id": "",
                "kind": "public",
                "host": "",
                "port": 443,
                "url": url,
                "cert_pin": "",
                "active": True,
                "current": True,
                "created": "",
                "hostname": "",
            },
            "generations": [],
        }
    cur = current_gen(state)
    cur_id = str(cur.get("id")) if cur else None
    gens = [public_gen(g, cur_id) for g in (state.get("generations") or []) if g.get("active", True)]
    gens.sort(key=lambda g: (0 if g["current"] else 1, int(g["port"] or 0)))
    return {
        "managed": True,
        "current": public_gen(cur, cur_id),
        "generations": gens,
    }


def _host_for_url(host):
    return "[" + host + "]" if ":" in host and not host.startswith("[") else host


def _url_for(host, port, scheme="https"):
    if int(port) == 443:
        return "%s://%s" % (scheme, _host_for_url(host))
    return "%s://%s:%s" % (scheme, _host_for_url(host), int(port))


def _is_ip(host):
    try:
        ipaddress.ip_address(str(host).strip("[]"))
        return True
    except Exception:
        return False


def _cert_fingerprint(cert_path):
    pem = _read(cert_path)
    if not pem:
        raise RuntimeError("certificate not readable: " + cert_path)
    der = ssl.PEM_cert_to_DER_cert(pem)
    return hashlib.sha256(der).hexdigest()


def _tls_dir(base):
    env = (os.environ.get("KK_TLS_DIR") or "").strip()
    if env:
        return env
    if os.name != "nt" and os.path.isdir("/etc/caddy"):
        return "/etc/caddy/kk-tls"
    return os.path.join(base, "tls")


def _cert_group_gid():
    try:
        import grp
        return grp.getgrnam("caddy").gr_gid
    except Exception:
        return None


def _chown_root_caddy(path):
    try:
        gid = _cert_group_gid()
        if gid is not None:
            os.chown(path, 0, gid)
    except Exception:
        pass


def generate_self_signed(base, gen_id, host):
    host = str(host).strip("[]")
    root = _tls_dir(base)
    d = os.path.join(root, "gen" + str(gen_id))
    os.makedirs(d, exist_ok=True)
    for p in (root, d):
        try:
            os.chmod(p, 0o750)
            _chown_root_caddy(p)
        except Exception:
            pass
    cert = os.path.join(d, "cert.pem")
    key = os.path.join(d, "key.pem")
    san = ("IP:" + host) if _is_ip(host) else ("DNS:" + host)
    rc, out = _run([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes",
        "-days", "36500",
        "-keyout", key, "-out", cert,
        "-subj", "/CN=Kiberkit Server",
        "-addext", "subjectAltName=" + san,
        "-addext", "basicConstraints=critical,CA:FALSE",
        "-addext", "keyUsage=critical,digitalSignature,keyEncipherment",
        "-addext", "extendedKeyUsage=serverAuth",
    ], timeout=60)
    if rc != 0:
        raise RuntimeError("openssl failed: " + out[-400:])
    try:
        os.chmod(key, 0o640)
        _chown_root_caddy(key)
        if os.name == "nt":
            os.chmod(cert, 0o644)
    except Exception:
        pass
    return {
        "cert": cert.replace("\\", "/"),
        "key": key.replace("\\", "/"),
        "cert_pin": _cert_fingerprint(cert),
    }


def _unit_id(gen_id):
    return re.sub(r"[^A-Za-z0-9_.-]", "", str(gen_id))


def _unit_name(gen_id):
    return "kk-caddy-gen" + _unit_id(gen_id)


def _unit_path(gen_id):
    return "/etc/systemd/system/" + _unit_name(gen_id) + ".service"


def _config_path(base, gen_id):
    return os.path.join(_tls_dir(base), "gen" + _unit_id(gen_id) + ".caddy")


def _render_gen_caddyfile(base, gen):
    gen_id = str(gen.get("id", ""))
    host = gen.get("host", "")
    port = int(gen.get("port") or 443)
    kind = gen.get("kind", "self-signed")
    site = _url_for(host, port, "https")
    routes = []
    for route in ROUTES:
        routes.extend([
            "\thandle %s {" % route,
            "\t\treverse_proxy 127.0.0.1:8098 {",
            "\t\t\theader_up X-KK-Tls-Gen %s" % gen_id,
            "\t\t}",
            "\t}",
        ])
    if kind == "domain":
        lines = ["{", "\tadmin off", "}", "", site + " {"]
    else:
        cert = str(gen.get("cert", "")).replace("\\", "/")
        key = str(gen.get("key", "")).replace("\\", "/")
        if not cert.startswith("/"):
            cert = os.path.join(base, cert).replace("\\", "/")
        if not key.startswith("/"):
            key = os.path.join(base, key).replace("\\", "/")
        lines = ["{", "\tadmin off", "\tauto_https off", "}", "", site + " {", "\ttls %s %s" % (cert, key)]
    lines.extend(["\troot * /var/www/kit", "\tencode gzip"])
    lines.extend(routes)
    lines.extend(["\tfile_server", "}", ""])
    return "\n".join(lines)


def _render_unit(gen_id, config_path):
    caddy = shutil.which("caddy") or "/usr/bin/caddy"
    return "\n".join([
        "[Unit]",
        "Description=Kiberkit TLS listener gen %s" % gen_id,
        "After=network-online.target",
        "Wants=network-online.target",
        "",
        "[Service]",
        "Type=simple",
        "User=caddy",
        "Group=caddy",
        "Environment=HOME=/var/lib/caddy",
        "AmbientCapabilities=CAP_NET_BIND_SERVICE",
        "ExecStart=%s run --config %s --adapter caddyfile" % (caddy, config_path),
        "Restart=on-failure",
        "RestartSec=1",
        "LimitNOFILE=1048576",
        "",
        "[Install]",
        "WantedBy=multi-user.target",
        "",
    ])


def _service_state(name):
    rc, out = _run(["systemctl", "is-active", name], timeout=10)
    return out.strip()


def apply_generations(base, state):
    """Reconciles per-generation Caddy services and configs with state."""
    gens = [g for g in (state.get("generations") or []) if g.get("active", True)]
    if not gens:
        raise RuntimeError("no active TLS generations to serve")
    try:
        os.makedirs("/var/www/kit", exist_ok=True)
    except Exception:
        pass
    if os.name == "nt":
        raise RuntimeError("per-generation Caddy services are supported on Linux only")

    caddy = shutil.which("caddy") or "/usr/bin/caddy"
    if not os.path.exists(caddy):
        raise RuntimeError("caddy binary not found")

    # Validate every active generation config before changing anything.
    rendered = {}
    for gen in gens:
        gid = str(gen.get("id", ""))
        if not gid or not gen.get("host"):
            raise RuntimeError("invalid TLS generation entry")
        text = _render_gen_caddyfile(base, gen)
        config_path = _config_path(base, gid)
        tmp = config_path + ".tmp"
        _write_text(tmp, text)
        rc, out = _run([caddy, "validate", "--config", tmp, "--adapter", "caddyfile"], timeout=30)
        if rc != 0:
            try:
                os.remove(tmp)
            except Exception:
                pass
            raise RuntimeError("caddy validate failed for gen %s: %s" % (gid, out[-500:]))
        rendered[gid] = (config_path, text, tmp)

    try:
        os.makedirs("/var/lib/caddy", exist_ok=True)
        import grp
        import pwd
        os.chown("/var/lib/caddy", pwd.getpwnam("caddy").pw_uid, grp.getgrnam("caddy").gr_gid)
    except Exception:
        pass

    was_caddy_active = _service_state("caddy") == "active"
    _run(["systemctl", "stop", "caddy"], timeout=20)
    _run(["systemctl", "disable", "caddy"], timeout=20)

    desired = {_unit_name(gid): gid for gid in rendered}
    backups = {}
    removed_backups = []
    started_new = []
    try:
        for gid, (config_path, text, tmp) in rendered.items():
            unit = _unit_path(gid)
            unit_text = _render_unit(gid, config_path)
            prev_cfg = _read(config_path)
            prev_unit = _read(unit)
            backups[gid] = (config_path, prev_cfg, unit, prev_unit)
            if prev_cfg != text:
                os.replace(tmp, config_path)
            else:
                try:
                    os.remove(tmp)
                except Exception:
                    pass
            if prev_unit != unit_text:
                _write_text(unit, unit_text)

        # Remove units/configs of retired generations.
        for unit_file in glob.glob("/etc/systemd/system/kk-caddy-gen*.service"):
            name = os.path.basename(unit_file)[:-len(".service")]
            if name in desired:
                continue
            old_unit = _read(unit_file)
            _run(["systemctl", "disable", "--now", name], timeout=20)
            old_gid = name[len("kk-caddy-gen"):] if name.startswith("kk-caddy-gen") else ""
            old_cfg_path = _config_path(base, old_gid) if old_gid else ""
            old_cfg = _read(old_cfg_path) if old_cfg_path else None
            removed_backups.append((name, unit_file, old_unit, old_cfg_path, old_cfg))
            try:
                os.remove(unit_file)
            except Exception:
                pass
            if old_cfg_path and os.path.exists(old_cfg_path):
                try:
                    os.remove(old_cfg_path)
                except Exception:
                    pass
        for cfg_file in glob.glob(os.path.join(_tls_dir(base), "gen*.caddy")):
            gid = os.path.basename(cfg_file)[3:-len(".caddy")]
            if gid and ("kk-caddy-gen" + gid) not in desired:
                try:
                    os.remove(cfg_file)
                except Exception:
                    pass

        rc, out = _run(["systemctl", "daemon-reload"], timeout=20)
        if rc != 0:
            raise RuntimeError("systemctl daemon-reload failed: " + out[-300:])
        for name in desired:
            _run(["systemctl", "enable", name], timeout=20)
            gid = desired[name]
            prev_cfg, prev_unit = backups[gid][1], backups[gid][3]
            config_path = backups[gid][0]
            changed = prev_cfg != rendered[gid][1] or prev_unit != _read(_unit_path(gid))
            active = _service_state(name) == "active"
            if changed or not active:
                rc, out = _run(["systemctl", "restart", name], timeout=25)
                if rc != 0:
                    raise RuntimeError("start %s failed: %s" % (name, out[-400:]))
                if prev_unit is None:
                    started_new.append(name)
                time.sleep(0.4)
            if _service_state(name) != "active":
                raise RuntimeError("%s is not active after start" % name)
    except Exception:
        # Roll back files and services to the previous state.
        for gid, (config_path, prev_cfg, unit, prev_unit) in backups.items():
            try:
                if prev_cfg is None:
                    if os.path.exists(config_path):
                        os.remove(config_path)
                else:
                    _write_text(config_path, prev_cfg)
                if prev_unit is None:
                    if os.path.exists(unit):
                        os.remove(unit)
                else:
                    _write_text(unit, prev_unit)
            except Exception:
                pass
        for name, unit_file, old_unit, old_cfg_path, old_cfg in removed_backups:
            try:
                if old_unit is not None:
                    _write_text(unit_file, old_unit)
                if old_cfg_path and old_cfg is not None:
                    _write_text(old_cfg_path, old_cfg)
            except Exception:
                pass
        _run(["systemctl", "daemon-reload"], timeout=20)
        for name in started_new:
            _run(["systemctl", "disable", "--now", name], timeout=20)
        for gid, (config_path, prev_cfg, unit, prev_unit) in backups.items():
            if prev_unit is not None:
                _run(["systemctl", "restart", _unit_name(gid)], timeout=25)
        for name, unit_file, old_unit, old_cfg_path, old_cfg in removed_backups:
            if old_unit is not None:
                _run(["systemctl", "enable", "--now", name], timeout=25)
        if was_caddy_active:
            _run(["systemctl", "enable", "--now", "caddy"], timeout=25)
        raise


def _update_config_url(base, url):
    path = os.path.join(base, "config.json")
    cfg = _read_json(path, {}) or {}
    if cfg.get("public_url") != url:
        cfg["public_url"] = url
        _write_json(path, cfg, 0o600)


def _parse_url(url):
    from urllib.parse import urlparse
    u = urlparse((url or "").strip())
    host = (u.hostname or "").strip("[]")
    return u.scheme.lower(), host, u.port


def _new_gen_id(state):
    ids = []
    for g in state.get("generations") or []:
        try:
            ids.append(int(str(g.get("id", "0"))))
        except Exception:
            pass
    return str(max(ids or [0]) + 1)


def _next_port(state, hint=None):
    used = {int(g.get("port") or 0) for g in (state.get("generations") or []) if g.get("active", True)}
    if hint and 1 < int(hint) < 65536 and int(hint) not in used:
        state["next_port"] = max(int(state.get("next_port") or 8444), int(hint) + 1)
        return int(hint)
    port = max(8443, int(state.get("next_port") or 8444))
    while port in used and port < 65535:
        port += 1
    state["next_port"] = port + 1
    return port


def _now():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def _set_current(state, keep_id):
    for g in state.get("generations") or []:
        g["current"] = str(g.get("id")) == str(keep_id)


def deploy(base, caddyfile, url, mode="auto"):
    """Called by deploy_vps.sh. Returns (handled, result_dict)."""
    cfg = _read_json(os.path.join(base, "config.json"), {}) or {}
    requested = (url or cfg.get("public_url") or "").strip().rstrip("/")
    if not requested:
        return False, {}
    scheme, host, req_port = _parse_url(requested)
    if not host:
        return False, {}
    mode = (mode or os.environ.get("KK_TLS_MODE") or "auto").strip().lower()
    if mode in ("plain-http", "http", "off", "0"):
        return False, {}
    old_state = load_state(base)
    if not old_state.get("managed") and not _is_ip(host):
        return False, {}

    state = copy.deepcopy(old_state)
    if not state.get("managed"):
        port = _next_port({}, req_port if req_port not in (None, 80, 443) else 8443)
        gen_id = "1"
        cert_info = generate_self_signed(base, gen_id, host)
        state = {
            "managed": True,
            "generations": [{
                "id": gen_id,
                "kind": "self-signed",
                "host": host,
                "port": port,
                "url": _url_for(host, port),
                "active": True,
                "current": True,
                "created": _now(),
                **cert_info,
            }],
            "next_port": max(8444, port + 1),
        }
    else:
        cur = current_gen(state)
        if _is_ip(host):
            if cur and str(cur.get("host")) == host:
                if req_port and req_port not in (443,) and int(cur.get("port")) != int(req_port):
                    existing = next((g for g in state["generations"]
                                     if g.get("host") == host and int(g.get("port")) == int(req_port) and g.get("active", True)), None)
                    if existing is not None:
                        _set_current(state, existing["id"])
                    else:
                        gen_id = _new_gen_id(state)
                        port = _next_port(state, req_port)
                        cert_info = generate_self_signed(base, gen_id, host)
                        _set_current(state, gen_id)
                        state["generations"].append({
                            "id": gen_id, "kind": "self-signed", "host": host, "port": port,
                            "url": _url_for(host, port), "active": True, "current": True,
                            "created": _now(), **cert_info,
                        })
            else:
                gen_id = _new_gen_id(state)
                port = _next_port(state, req_port if req_port not in (None, 80, 443) else None)
                cert_info = generate_self_signed(base, gen_id, host)
                _set_current(state, gen_id)
                state["generations"].append({
                    "id": gen_id, "kind": "self-signed", "host": host, "port": port,
                    "url": _url_for(host, port), "active": True, "current": True,
                    "created": _now(), **cert_info,
                })
        else:
            port = int(req_port or 443)
            existing = next((g for g in state["generations"]
                             if g.get("kind") == "domain" and g.get("host") == host
                             and int(g.get("port") or 443) == port and g.get("active", True)), None)
            if existing is not None:
                _set_current(state, existing["id"])
            else:
                gen_id = _new_gen_id(state)
                _set_current(state, gen_id)
                state["generations"].append({
                    "id": gen_id, "kind": "domain", "host": host, "port": port,
                    "url": _url_for(host, port), "active": True, "current": True,
                    "cert_pin": "", "cert": "", "key": "",
                    "created": _now(),
                })

    cur = current_gen(state)
    if not cur:
        raise RuntimeError("no current TLS generation")
    apply_generations(base, state)
    save_state(base, state)
    _update_config_url(base, cur.get("url", ""))
    return True, {
        "gen": str(cur.get("id", "")),
        "url": cur.get("url", ""),
        "pin": cur.get("cert_pin", ""),
        "kind": cur.get("kind", ""),
    }


def rotate(base, caddyfile="/etc/caddy/Caddyfile"):
    state = load_state(base)
    if not state.get("managed"):
        raise RuntimeError("TLS is not managed (public domain certificate); rotation is not required")
    cur = current_gen(state)
    if not cur:
        raise RuntimeError("no active TLS generation")
    if cur.get("kind") != "self-signed":
        raise RuntimeError("current generation uses public domain certificate; rotation is not required")
    host = str(cur.get("host", ""))
    if not host:
        raise RuntimeError("current generation has no host")
    new_state = copy.deepcopy(state)
    gen_id = _new_gen_id(new_state)
    port = _next_port(new_state)
    cert_info = generate_self_signed(base, gen_id, host)
    new_gen = {
        "id": gen_id,
        "kind": "self-signed",
        "host": host,
        "port": port,
        "url": _url_for(host, port),
        "active": True,
        "current": True,
        "created": _now(),
        **cert_info,
    }
    _set_current(new_state, gen_id)
    new_state["generations"].append(new_gen)
    try:
        apply_generations(base, new_state)
    except Exception:
        if os.path.isdir(os.path.dirname(cert_info["cert"])):
            shutil.rmtree(os.path.dirname(cert_info["cert"]), ignore_errors=True)
        raise
    save_state(base, new_state)
    _update_config_url(base, new_gen["url"])
    return new_state


def retire(base, caddyfile, gen_ids):
    state = load_state(base)
    if not state.get("managed"):
        return state
    cur = current_gen(state)
    cur_id = str(cur.get("id")) if cur else ""
    remove = {str(x) for x in gen_ids if str(x) != cur_id}
    if not remove:
        return state
    new_state = copy.deepcopy(state)
    kept = []
    removed = []
    for g in new_state.get("generations") or []:
        gid = str(g.get("id"))
        if gid in remove and not g.get("current") and g.get("active", True):
            removed.append(g)
            continue
        kept.append(g)
    if not removed:
        return state
    new_state["generations"] = kept
    apply_generations(base, new_state)
    save_state(base, new_state)
    for g in removed:
        gid = str(g.get("id"))
        if g.get("kind") == "self-signed":
            dirs = set()
            cert = str(g.get("cert") or "")
            if cert:
                full = cert if os.path.isabs(cert) else os.path.join(base, cert)
                dirs.add(os.path.dirname(full))
            dirs.add(os.path.join(base, "tls", "gen" + gid))
            for d in dirs:
                try:
                    if d and os.path.basename(d.rstrip("/\\")) == "gen" + gid and os.path.isdir(d):
                        shutil.rmtree(d, ignore_errors=True)
                except Exception:
                    pass
        cfg = _config_path(base, gid)
        try:
            if os.path.exists(cfg):
                os.remove(cfg)
        except Exception:
            pass
    return new_state


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    p_dep = sub.add_parser("deploy")
    p_dep.add_argument("--base", default="/opt/kiberkit-control")
    p_dep.add_argument("--caddyfile", default="/etc/caddy/Caddyfile")
    p_dep.add_argument("--url", default="")
    p_dep.add_argument("--mode", default="auto")
    p_dep.add_argument("--result", default="")
    p_rot = sub.add_parser("rotate")
    p_rot.add_argument("--base", default="/opt/kiberkit-control")
    p_rot.add_argument("--caddyfile", default="/etc/caddy/Caddyfile")
    p_ret = sub.add_parser("retire")
    p_ret.add_argument("--base", default="/opt/kiberkit-control")
    p_ret.add_argument("--caddyfile", default="/etc/caddy/Caddyfile")
    p_ret.add_argument("--ids", nargs="+", required=True)
    p_info = sub.add_parser("info")
    p_info.add_argument("--base", default="/opt/kiberkit-control")
    p_apply = sub.add_parser("apply")
    p_apply.add_argument("--base", default="/opt/kiberkit-control")
    args = parser.parse_args()

    try:
        if args.cmd == "deploy":
            handled, result = deploy(args.base, args.caddyfile, args.url, args.mode)
            lines = ["handled=1" if handled else "handled=0"]
            if handled:
                lines.extend([
                    "tls_gen=" + str(result.get("gen", "")),
                    "tls_url=" + str(result.get("url", "")),
                    "tls_pin=" + str(result.get("pin", "")),
                    "tls_kind=" + str(result.get("kind", "")),
                ])
            text = "\n".join(lines) + "\n"
            if args.result:
                _write_text(args.result, text, 0o600)
            sys.stdout.write(text)
            return 0
        if args.cmd == "rotate":
            state = rotate(args.base, args.caddyfile)
            print(json.dumps({"ok": True, "current": public_gen(current_gen(state))}, ensure_ascii=False))
            return 0
        if args.cmd == "retire":
            state = retire(args.base, args.caddyfile, args.ids)
            print(json.dumps({"ok": True, "generations": [public_gen(g) for g in state.get("generations", []) if g.get("active", True)]}, ensure_ascii=False))
            return 0
        if args.cmd == "apply":
            state = load_state(args.base)
            apply_generations(args.base, state)
            print(json.dumps({"ok": True, "generations": [public_gen(g) for g in state.get("generations", []) if g.get("active", True)]}, ensure_ascii=False))
            return 0
        if args.cmd == "info":
            print(json.dumps(info(args.base), ensure_ascii=False))
            return 0
    except Exception as e:
        sys.stderr.write(str(e) + "\n")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
