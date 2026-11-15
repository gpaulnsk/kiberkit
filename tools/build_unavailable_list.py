#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_unavailable_list.py - build the 4th list: domains that are unreachable
through the verified routes right now (kit proxy, ISP direct, VPS), so they can
be re-checked later.

Sources
  artifacts/list_check.csv      proxy / direct sweep over the three VPN lists
  artifacts/vps_probe*.txt      VPS answers for the transport-dead domains
  artifacts/vps_recheck*.txt    post-rule recheck through the kit proxy

Only transport failures count (TLS / TO / DNS / ERR / 000). HTTP answers such as
403/404 are excluded: the host is alive, that is an anti-bot wall or an empty
root, not a routing problem.

Outputs
  tools/lists/unavailable.txt   plain domain per line (machine re-check)
  tools/lists/unavailable.md    table with group and last codes (human)
Usage: python tools/build_unavailable_list.py
"""

from __future__ import annotations

import csv
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "artifacts"
LISTS = ROOT / "tools" / "lists"


def read_pairs(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    raw = path.read_bytes()
    try:
        text = raw.decode("utf-16")
    except Exception:
        text = raw.decode("utf-8", errors="replace")
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].isdigit():
            out[parts[0]] = parts[1]
    return out


def transport(value: str) -> bool:
    return (not value) or (not value.isdigit())


def main() -> int:
    rows = list(csv.DictReader((ART / "list_check.csv").open(encoding="utf-8")))
    group = {r["domain"]: r["group"] for r in rows}
    dead_both = [r["domain"] for r in rows if transport(r["proxy"]) and transport(r["direct_if_failed"])]

    vps1 = read_pairs(ART / "vps_probe.txt")
    vps2 = read_pairs(ART / "vps_probe2.txt")
    vps_ok = {d for d, c in {**vps1, **vps2}.items() if c != "000"}

    recheck = read_pairs(ART / "vps_recheck.txt")
    recheck_fail = {d for d, c in recheck.items() if c == "000"}

    entries: dict[str, dict[str, str]] = {}

    for d in dead_both:
        if d in vps_ok:
            continue  # reachable via VPS, now routed there
        entries[d] = {
            "group": group.get(d, "?"),
            "proxy": "fail",
            "direct": "fail",
            "vps": (vps1.get(d) or vps2.get(d) or "000"),
            "why": "dead from VPS as well",
        }

    for d in sorted(recheck_fail):
        if d in entries:
            continue
        entries[d] = {
            "group": group.get(d, "?"),
            "proxy": "fail",
            "direct": "fail",
            "vps": (vps1.get(d) or vps2.get(d) or "?"),
            "why": "VPS answers, but the kit path still times out",
        }

    txt = LISTS / "unavailable.txt"
    md = LISTS / "unavailable.md"
    domains = sorted(entries)
    txt.write_text("".join(d + "\n" for d in domains), encoding="utf-8", newline="\n")

    lines = [
        "# Недоступные ресурсы (проверены 15.11.2026)",
        "",
        "Собрано `tools/build_unavailable_list.py` из полного прогона списков: не отвечают",
        "ни через кит (`127.0.0.1:7890`), ни напрямую с ISP, ни с VPS (Helsinki).",
        "HTTP-ответы 403/404 сюда **не** входят — хост жив, это антибот или пустой корень.",
        "",
        "Перепроверка позже: `python tools/check_lists.py` (группа `UNAVAILABLE`)",
        "или точечно `curl.exe -x http://127.0.0.1:7890 -sS -m 10 -o NUL -w \"%{http_code}\" https://<домен>/`.",
        "",
        "| Домен | Список | proxy | direct | vps | Причина |",
        "|---|---|---|---|---|---|",
    ]
    for d in domains:
        e = entries[d]
        lines.append("| %s | %s | %s | %s | %s | %s |" % (
            d, e["group"], e["proxy"], e["direct"], e["vps"], e["why"]))
    md.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")

    print("unavailable domains:", len(domains))
    print("by group:", Counter(entries[d]["group"] for d in domains).most_common())
    print("txt:", txt)
    print("md :", md)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
