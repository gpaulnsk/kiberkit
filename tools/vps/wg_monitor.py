#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""wg_monitor.py - record per-slot WireGuard activity on the VPS.

Runs from kit-wg-monitor.timer every 5 minutes:
  docker exec amnezia-wg awg show wg0 dump
    -> /opt/kit-wg-state.json

For every peer with AllowedIPs 10.8.2.N/32 the state keeps:
  last_handshake   max unix time ever seen for this slot (survives peer re-add)
  last_seen_at     ISO of that handshake
  first_seen_at    first handshake ever recorded
  rx / tx          current counters (reset on peer re-create)
  traffic_acc      accumulated bytes across counter resets
  endpoint         last endpoint
  updated_at       when this record was refreshed

State file is 0600: it has no keys, only public endpoints and counters.
Stdlib only.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import time
from datetime import datetime, timezone

STATE = "/opt/kit-wg-state.json"
CMD = ["docker", "exec", "amnezia-wg", "awg", "show", "wg0", "dump"]
SLOT_RE = re.compile(r"10\.8\.2\.(\d+)/32")


def iso(ts: int) -> str | None:
    if not ts:
        return None
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_state() -> dict:
    try:
        with open(STATE, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def save_state(data: dict) -> None:
    tmp = STATE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    os.chmod(tmp, 0o600)
    os.replace(tmp, STATE)


def parse_dump(text: str) -> dict[int, dict]:
    peers: dict[int, dict] = {}
    for line in text.splitlines()[1:]:
        fields = line.split("\t")
        if len(fields) < 8:
            continue
        match = SLOT_RE.search(fields[3])
        if not match:
            continue
        try:
            handshake, rx, tx = int(fields[4]), int(fields[5]), int(fields[6])
        except ValueError:
            continue
        peers[int(match.group(1))] = {
            "pub": fields[0],
            "endpoint": "" if fields[2] in ("(none)", "") else fields[2],
            "handshake": handshake,
            "rx": rx,
            "tx": tx,
        }
    return peers


def main() -> int:
    res = subprocess.run(CMD, capture_output=True, text=True)
    if res.returncode != 0:
        print("wg dump failed: %s" % (res.stderr or "").strip())
        return 1

    now = int(time.time())
    old = load_state()
    old_peers = old.get("peers") or {}
    peers = parse_dump(res.stdout or "")
    out = {}
    for slot, cur in sorted(peers.items()):
        prev = old_peers.get(str(slot)) or {}
        total = cur["rx"] + cur["tx"]
        prev_total = int(prev.get("rx") or 0) + int(prev.get("tx") or 0)
        acc = int(prev.get("traffic_acc") or 0)
        if total < prev_total:
            acc += total
        else:
            acc += total - prev_total

        handshake = max(int(prev.get("last_handshake") or 0), cur["handshake"])
        first = int(prev.get("first_seen_ts") or 0)
        if cur["handshake"] and not first:
            first = cur["handshake"]
        out[str(slot)] = {
            "pub": cur["pub"],
            "endpoint": cur["endpoint"] or prev.get("endpoint") or "",
            "last_handshake": handshake,
            "last_seen_at": iso(handshake),
            "first_seen_at": iso(first),
            "first_seen_ts": first,
            "rx": cur["rx"],
            "tx": cur["tx"],
            "traffic_acc": acc,
            "traffic_mb": round(acc / 1048576.0, 1),
            "updated_at": iso(now),
        }

    save_state({
        "schema": 1,
        "updated_at": iso(now),
        "updated_ts": now,
        "peers": out,
    })
    seen = sum(1 for p in out.values() if p.get("last_handshake"))
    print("peers: %d, with handshake: %d" % (len(out), seen))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
