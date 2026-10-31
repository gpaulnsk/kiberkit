#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build a Portal WG / AmneziaWG .conf from a kit client profile.

Usage:  python tools/make_portalwg_conf.py 22
Output: sandbox_portal/client22.conf   (contains a private key - gitignored)

The kit profile stores AmneziaWG options (jc/jmin/jmax/s1..s4/h1..h4); Portal WG
(amneziawg-windows) accepts the same names in a plain WireGuard-style .conf.
"""
from __future__ import annotations

import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "sandbox_portal"
DNS = "1.1.1.1, 8.8.8.8"


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    setconf = "--setconf" in sys.argv[1:]
    host = "--host" in sys.argv[1:]
    slot = int(args[0]) if args else 22
    folder = ROOT / "kiberkit" / "configs" / f"client{slot}" / "profiles"
    prof = next(folder.glob("*.yaml"))
    data = yaml.safe_load(prof.read_text("utf-8"))
    node = data["proxies"][0]
    opts = node.get("amnezia-wg-option") or {}
    address = str(node["ip"]).replace("/24", "/32")

    header = [
        "# Portal WG / AmneziaWG client %d (generated from %s)" % (slot, prof.name),
        "[Interface]",
        "PrivateKey = %s" % node["private-key"],
    ]
    if not setconf:
        header.append("Address = %s" % address)
        if not host:
            header.append("DNS = %s" % DNS)
        header.append("MTU = %s" % node.get("mtu", 1280))
    opts_lines = [
        "Jc = %s" % opts.get("jc", 6),
        "Jmin = %s" % opts.get("jmin", 10),
        "Jmax = %s" % opts.get("jmax", 50),
        "S1 = %s" % opts.get("s1", 70),
        "S2 = %s" % opts.get("s2", 63),
        "S3 = %s" % opts.get("s3", 56),
        "S4 = %s" % opts.get("s4", 12),
        "H1 = %s" % opts.get("h1", 1),
        "H2 = %s" % opts.get("h2", 2),
        "H3 = %s" % opts.get("h3", 3),
        "H4 = %s" % opts.get("h4", 4),
        "",
        "[Peer]",
        "PublicKey = %s" % node["public-key"],
        "AllowedIPs = %s" % ("10.8.2.2/32" if (setconf or host) else "0.0.0.0/0, ::/0"),
        "Endpoint = %s:%s" % (node["server"], node["port"]),
        "PersistentKeepalive = 25",
        "",
    ]
    lines = header + opts_lines
    OUT_DIR.mkdir(exist_ok=True)
    if setconf:
        ext = "setconf"
    elif host:
        ext = "host.conf"
    else:
        ext = "conf"
    out = OUT_DIR / f"client{slot}.{ext}"
    out.write_text("\n".join(lines), "utf-8", newline="\r\n")
    print("written:", out)
    print("slot:", slot, "address:", address, "endpoint:", node["server"], node["port"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
