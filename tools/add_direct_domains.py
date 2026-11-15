#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""add_vps_domains.py - route the given domains DIRECT (RU resources that only work without a proxy).

Input: a text file with "domain code" lines (output of tools/vps_probe.sh).
Domains whose code is a real HTTP answer (not 000) are added as
`DOMAIN-SUFFIX,<domain>,DIRECT` right after the priority block
(OpenCode / Dzen / rutracker), i.e. above HODCA and MATCH.

Idempotent. Patches 20 kit profiles + Kiber-amnezia-06.yaml + installed profile.
Backups: settings-backup-3110/direct-domains-pre-patch/

Usage: python tools/add_vps_domains.py artifacts/vps_alive.txt [artifact2...]
"""

from __future__ import annotations

import os
import re
import shutil
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
GROUP = "DIRECT"
BACKUP = ROOT / "settings-backup-3110" / "direct-domains-pre-patch"
PRIORITY = (
    "DOMAIN-SUFFIX,opencode.ai",
    "DOMAIN-SUFFIX,models.dev",
    "DOMAIN-SUFFIX,dzen.ru",
    "DOMAIN-SUFFIX,zen.yandex.ru",
    "DOMAIN-SUFFIX,dzeninfra.ru",
    "DOMAIN-SUFFIX,yandex.net",
    "DOMAIN-SUFFIX,yastatic.net",
    "DOMAIN-SUFFIX,rutracker.org",
)


def load_domains(paths: list[str]) -> list[str]:
    doms: set[str] = set()
    for path in paths:
        for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
            parts = line.split()
            if len(parts) < 2:
                continue
            dom, code = parts[0].strip().lower(), parts[1]
            if not re.match(r"^[a-z0-9][a-z0-9.-]+\.[a-z]{2,}$", dom):
                continue
            if code.isdigit() and code != "000":
                doms.add(dom)
    return sorted(doms)


def existing_rules(text: str) -> set[str]:
    return set(re.findall(r"^\s*-\s*DOMAIN-SUFFIX,([^,]+),", text, flags=re.M))


def patch(path: Path, sub: str, domains: list[str]) -> tuple[str, int]:
    text = path.read_text(encoding="utf-8")
    have = existing_rules(text)
    todo = [d for d in domains if d not in have]
    if not todo:
        return "skip", 0

    lines = text.splitlines(keepends=True)
    idx = next((i for i, line in enumerate(lines) if line.strip() == "rules:"), None)
    if idx is None:
        return "no-rules", 0

    insert_at = idx + 1
    while insert_at < len(lines):
        body = lines[insert_at].strip()
        if not body.startswith("- "):
            break
        if any(body.startswith("- " + p) for p in PRIORITY):
            insert_at += 1
            continue
        break

    dst = BACKUP / sub
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, dst)

    nl = "\r\n" if lines[idx].endswith("\r\n") else "\n"
    new_lines = ["  - DOMAIN-SUFFIX,%s,%s%s" % (d, GROUP, nl) for d in todo]
    lines[insert_at:insert_at] = new_lines
    path.write_text("".join(lines), encoding="utf-8", newline="")
    return "patched", len(todo)


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: python tools/add_vps_domains.py <probe.txt> [...]")
        return 2
    domains = load_domains(sys.argv[1:])
    if not domains:
        print("no domains in input")
        return 1
    print("domains to route via VPS: %d" % len(domains))

    targets: list[tuple[Path, str]] = []
    for prof in sorted((ROOT / "kiberkit" / "configs").glob("client*/profiles/*.yaml")):
        targets.append((prof, "kit/%s-%s" % (prof.parent.parent.name, prof.name)))
    owner = ROOT / "Kiber-amnezia-06.yaml"
    if owner.exists():
        targets.append((owner, "Kiber-amnezia-06.yaml"))
    appdata = os.environ.get("APPDATA")
    if appdata:
        for prof in sorted((Path(appdata) / "KiberportalX" / "profiles").glob("*.yaml")):
            targets.append((prof, "installed/%s" % prof.name))

    total = 0
    for path, sub in targets:
        try:
            status, added = patch(path, sub, domains)
        except Exception as exc:
            print("ERROR", path, exc)
            continue
        total += added
        print("%-8s +%d %s" % (status, added, path))

    bad = []
    for path, _ in targets:
        try:
            cfg = yaml.safe_load(path.read_text("utf-8"))
            rules = cfg.get("rules") or []
            missing = [d for d in domains[:50] if not any(str(r).endswith("," + GROUP) and str(r).startswith("DOMAIN-SUFFIX,%s," % d) for r in rules)]
            if missing:
                bad.append((str(path), "missing %d" % len(missing)))
        except Exception as exc:
            bad.append((str(path), str(exc)[:80]))
    print("rules added:", total, "| gaps:", bad or "none")
    return 0 if not bad else 1


if __name__ == "__main__":
    raise SystemExit(main())
