#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Route rutracker.org through the VPS group.

Why: RKN blocks rutracker.org on the ISP path and the Cloudflare/WARP egress
returns 502. The VPS (Helsinki, FI) answers 200 with the full forum
(measured 2026-11: http_code=200, size=96503). The rule must sit above HODCA /
RULE-SET / MATCH.

Idempotent. Patches:
  kiberkit/configs/client*/profiles/*.yaml   (20 kit profiles)
  Kiber-amnezia-06.yaml                      (owner's profile)
  %APPDATA%/KiberportalX/profiles/*.yaml     (installed profiles, if present)

Backups: settings-backup-3110/rutracker-pre-patch/
Usage: python tools/add_rutracker.py [--dry-run]
"""
from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
GROUP = "ChatGPT-Швеция"
RULE = "  - DOMAIN-SUFFIX,rutracker.org,%s" % GROUP
MARKER = "DOMAIN-SUFFIX,rutracker.org,"
BACKUP = ROOT / "settings-backup-3110" / "rutracker-pre-patch"
# keep these blocks above ours when they are already at the top of `rules:`
AFTER = (
    "DOMAIN-SUFFIX,opencode.ai",
    "DOMAIN-SUFFIX,models.dev",
    "DOMAIN-SUFFIX,dzen.ru",
    "DOMAIN-SUFFIX,zen.yandex.ru",
    "DOMAIN-SUFFIX,dzeninfra.ru",
    "DOMAIN-SUFFIX,yandex.net",
    "DOMAIN-SUFFIX,yastatic.net",
)


def patch(path: Path, backup_sub: str, dry: bool) -> str:
    with open(path, "r", encoding="utf-8", newline="") as fh:
        text = fh.read()
    if MARKER in text:
        return "skip"
    lines = text.splitlines(keepends=True)
    idx = next((i for i, line in enumerate(lines) if line.strip() == "rules:"), None)
    if idx is None:
        return "no-rules"

    insert_at = idx + 1
    while insert_at < len(lines) and lines[insert_at].strip().startswith("- "):
        body = lines[insert_at].strip()
        if any(body.startswith("- " + a) for a in AFTER):
            insert_at += 1
            continue
        break

    if dry:
        return "would-patch@%d" % insert_at

    dst = BACKUP / backup_sub
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, dst)

    nl = "\r\n" if lines[idx].endswith("\r\n") else "\n"
    lines[insert_at:insert_at] = [RULE + nl]
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write("".join(lines))
    return "patched@%d" % insert_at


def main() -> int:
    dry = "--dry-run" in sys.argv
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

    counts: dict[str, int] = {}
    for path, sub in targets:
        try:
            status = patch(path, sub, dry)
        except Exception as exc:  # locked/readonly profile must not abort the rest
            print("ERROR", path, exc)
            continue
        key = status.split("@")[0]
        counts[key] = counts.get(key, 0) + 1
        print("%-14s %s" % (status, path))

    print("summary:", counts)
    bad = []
    for path, _ in targets:
        try:
            cfg = yaml.safe_load(path.read_text("utf-8"))
            rules = cfg.get("rules") or []
            if not any(str(r).startswith("DOMAIN-SUFFIX,rutracker.org,") for r in rules):
                bad.append((str(path), "rutracker rule missing"))
        except Exception as exc:
            bad.append((str(path), str(exc)[:80]))
    print("yaml/rule errors:", bad or "none")
    return 0 if not bad else 1


if __name__ == "__main__":
    raise SystemExit(main())
