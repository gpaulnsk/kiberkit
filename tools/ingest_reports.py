#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""ingest_reports.py - pull analyzer reports from the VPS and build rule proposals.

- copies /opt/kit-inbox/*.json to artifacts/inbox/ (ssh, read-only for the server);
- groups resources by host and verdict, counts distinct clients;
- writes artifacts/rule-proposals.md: candidates for DIRECT / VPS and dead hosts.

Nothing is changed automatically: the human reviews the table and applies the
existing patchers (tools/add_direct_domains.py / tools/add_vps_domains.py).

Usage: python tools/ingest_reports.py [--keep]
"""

from __future__ import annotations

import collections
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INBOX = ROOT / "artifacts" / "inbox"
OUT = ROOT / "artifacts" / "rule-proposals.md"
VPS = "root@46.226.165.226"


def pull() -> int:
    INBOX.mkdir(parents=True, exist_ok=True)
    p = subprocess.run(["scp", "-q", "-r", "%s:/opt/kit-inbox/*.json" % VPS, str(INBOX)],
                       capture_output=True, text=True)
    return p.returncode


def main() -> int:
    rc = pull()
    files = sorted(INBOX.glob("*.json"))
    if not files:
        print("no reports (scp rc=%d)" % rc)
        return 0

    by_host: dict[str, dict] = {}
    verdicts = collections.Counter()
    versions = collections.Counter()
    for f in files:
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except Exception:
            continue
        versions[data.get("version", "?")] += 1
        for r in data.get("resources", []):
            host = (r.get("host") or "").lower()
            verdict = r.get("verdict") or "?"
            if not host:
                continue
            entry = by_host.setdefault(host, {"clients": set(), "verdicts": collections.Counter(),
                                              "kit": set(), "direct": set(), "vps": set(),
                                              "kit_ms": [], "direct_ms": []})
            entry["clients"].add(data.get("client", "?"))
            entry["verdicts"][verdict] += 1
            entry["kit"].add(str(r.get("kit")))
            entry["direct"].add(str(r.get("direct")))
            entry["vps"].add(str(r.get("vps")))
            for key in ("kit_ms", "direct_ms"):
                try:
                    if r.get(key) is not None:
                        entry[key].append(int(r[key]))
                except Exception:
                    pass
            verdicts[verdict] += 1

    def max_ms(values: list[int]) -> str:
        return str(max(values)) if values else "—"

    def table(title: str, want: str) -> list[str]:
        rows = sorted(((h, e) for h, e in by_host.items()
                       if e["verdicts"][want] > 0),
                      key=lambda kv: -len(kv[1]["clients"]))
        lines = [("## " + title), "",
                 "| домен | клиентов | kit | direct | vps | kit ms | direct ms | slow |",
                 "|---|---|---|---|---|---|---|---|"]
        for h, e in rows[:40]:
            lines.append("| `%s` | %d | %s | %s | %s | %s | %s | %d |" % (
                h, len(e["clients"]), ",".join(sorted(e["kit"])),
                ",".join(sorted(e["direct"])), ",".join(sorted(e["vps"])),
                max_ms(e["kit_ms"]), max_ms(e["direct_ms"]), e["verdicts"]["slow"]))
        if not rows:
            lines.append("| — | — | — | — | — | — | — | — |")
        lines.append("")
        return lines

    lines = ["# Предложения по правилам (из отчётов анализатора)", "",
             "Отчётов: **%d**; версии кита: %s" % (
                 len(files), ", ".join("%s×%d" % (v, n) for v, n in versions.most_common())), "",
             "Вердикты: " + ", ".join("%s=%d" % (k, v) for k, v in verdicts.most_common()), ""]
    lines += table("Кандидаты в DIRECT (работают только напрямую)", "needs-direct")
    lines += table("Кандидаты в VPS (работают только через VPS)", "needs-vps")
    lines += table("Медленные через кит (slow)", "slow")
    lines += table("Мёртвые (не отвечают нигде)", "dead")

    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print("reports: %d; hosts: %d; proposals: %s" % (len(files), len(by_host), OUT))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
