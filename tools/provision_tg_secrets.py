#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""provision_tg_secrets.py - per-client MTProto secrets for the Telegram proxy.

For every kiberkit/configs/clientN:
  - keeps the existing secret from artifacts/tg-secrets.json or generates one;
  - writes configs/clientN/mtproto.txt with three tg:// links (ports 2443/2053/10443,
    fake-TLS secret ee<hex><hex(domain)>);
  - builds the server-side config.py for each port (USERS = all clients);
then uploads the three configs to the VPS and restarts the services.

Usage:
  python tools/provision_tg_secrets.py            # local files only
  python tools/provision_tg_secrets.py --upload   # + scp configs and restart
"""

from __future__ import annotations

import json
import secrets as rnd
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / "artifacts" / "tg-secrets.json"
CONFIGS = ROOT / "kiberkit" / "configs"
PORTS = [2443, 2053, 10443]
DOMAIN = "www.microsoft.com"
VPS = "root@46.226.165.226"


def hexstr(text: str) -> str:
    return text.encode("ascii").hex()


def main() -> int:
    existing: dict[str, str] = {}
    if CACHE.is_file():
        try:
            existing = json.loads(CACHE.read_text(encoding="utf-8"))
        except Exception:
            existing = {}

    secrets: dict[str, str] = {}
    for folder in sorted(p for p in CONFIGS.glob("client*") if p.is_dir()):
        name = folder.name
        sec = existing.get(name) or rnd.token_hex(16)
        secrets[name] = sec
        ee = "ee" + sec + hexstr(DOMAIN)
        lines = ["# Telegram MTProto proxy (VPS), fake-TLS",
                 "# Add in Telegram: Settings - Advanced - Connection type - Add proxy - MTProto",
                 "# The same secret on three ports; enable 'Auto-switch proxy' in Telegram."]
        for port in PORTS:
            lines.append("port %d: tg://proxy?server=46.226.165.226&port=%d&secret=%s" % (port, port, ee))
        (folder / "mtproto.txt").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")

    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text(json.dumps(secrets, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print("clients:", len(secrets))

    users = ",\n".join('    "%s": "%s"' % (k, v) for k, v in secrets.items())
    # keep the owner's existing secret so his Telegram entries stay valid
    owner = '    "paul": "48f0abae439b0015c2ac1ba1abdf1fc2"'
    users = owner + ",\n" + users
    for port in PORTS:
        cfg = (
            "PORT = %d\n"
            "USERS = {\n%s\n}\n"
            "PREFER_IPV6 = False\n"
            "USE_MIDDLE_PROXY = True\n"
            "VERBOSE = False\n"
            'TLS_DOMAIN = "%s"\n' % (port, users, DOMAIN)
        )
        path = ROOT / "artifacts" / ("mtproto_config_%d.py" % port)
        path.write_text(cfg, encoding="utf-8", newline="\n")
        print("config:", path.name)

    if "--upload" in sys.argv:
        for port in PORTS:
            remote = {
                2443: "/opt/mtproto/config.py",
                2053: "/opt/mtproto-2053/config.py",
                10443: "/opt/mtproto-10443/config.py",
            }[port]
            src = ROOT / "artifacts" / ("mtproto_config_%d.py" % port)
            subprocess.run(["scp", "-q", str(src), "%s:%s" % (VPS, remote)], check=False)
        subprocess.run(["ssh", "-T", VPS,
                        "systemctl restart mtprotoproxy mtprotoproxy-2053 mtprotoproxy-10443; "
                        "sleep 3; systemctl is-active mtprotoproxy mtprotoproxy-2053 mtprotoproxy-10443"],
                       check=False)
        print("uploaded and restarted")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
