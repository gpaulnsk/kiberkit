#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""vps_probe.py - check "both ways failed" domains from the VPS (Helsinki).

Reads artifacts/list_check.csv, takes rows whose proxy and direct checks both
failed at the transport level, asks the VPS for an HTTP code with a bounded
parallel loop, and writes artifacts/vps_probe.txt.

Usage: python tools/vps_probe.py [--limit 300]
"""

from __future__ import annotations

import argparse
import csv
import io
import subprocess
import sys
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = Path(__file__).resolve().parent.parent
CSV = ROOT / "artifacts" / "list_check.csv"
OUT = ROOT / "artifacts" / "vps_probe.txt"
SSH = ["ssh", "-T", "-o", "ConnectTimeout=15", "root@46.226.165.226"]


def transport(value: str) -> bool:
    if not value:
        return True
    if value.isdigit():
        return False
    return True


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=400)
    args = ap.parse_args()

    rows = list(csv.DictReader(CSV.open(encoding="utf-8")))
    targets = [r for r in rows
               if transport(r["proxy"]) and transport(r["direct_if_failed"])]
    targets.sort(key=lambda r: r["group"])
    targets = targets[: args.limit]
    print("transport-dead domains to probe:", len(targets))

    names = [r["domain"] for r in targets]
    payload = "\n".join(names) + "\n"
    script = (
        "tmp=$(mktemp)\n"
        "cat > \"$tmp\"\n"
        "cat \"$tmp\" | xargs -P 8 -I{} sh -c "
        "'c=$(curl -sS -L -m 10 -o /dev/null -w \"%{http_code}\" \"https://{}/\" 2>/dev/null); "
        "echo \"{} $c\"'\n"
        "rm -f \"$tmp\"\n"
    )
    p = subprocess.run(SSH + ["sh -s"], input=script + payload, capture_output=True,
                       text=True, errors="replace", timeout=1800)
    lines = [ln for ln in (p.stdout or "").splitlines() if ln.strip()]
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")

    codes = {}
    for ln in lines:
        parts = ln.rsplit(" ", 1)
        if len(parts) == 2:
            codes[parts[0]] = parts[1].strip()
    alive = [d for d, c in codes.items() if c.isdigit() and c != "000"]
    print("answers from VPS: %d / %d" % (len(alive), len(names)))
    by_group = {}
    for r in targets:
        if r["domain"] in alive:
            by_group[r["group"]] = by_group.get(r["group"], 0) + 1
    for g, n in sorted(by_group.items()):
        print("  %-12s reachable via VPS: %d" % (g, n))
    print("list: %s" % OUT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
