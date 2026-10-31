#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Route OpenCode (opencode.ai + models.dev) through the VPS group.

Why: HODCA (which contains opencode.ai) sends it to WARP.  TSPU now breaks the
WARP path for OpenCode (ECONNRESET); the VPS reaches opencode.ai / api.opencode.ai
/ models.dev with HTTP 200.  Explicit rules at the top of the rules list win
over HODCA and MATCH.

Idempotent. Patches:
  kiberkit/configs/client*/profiles/*.yaml   (20 kit profiles)
  Kiber-amnezia-06.yaml                      (owner's profile)
  %APPDATA%/KiberportalX/profiles/*.yaml     (installed profile, if present)

Backups: settings-backup-3110/opencode-pre-patch/
Usage: python tools/add_opencode.py
"""
from __future__ import annotations

import os
import shutil
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
GROUP = "ChatGPT-Швеция"
RULES = [
    "  - DOMAIN-SUFFIX,opencode.ai,%s" % GROUP,
    "  - DOMAIN-SUFFIX,models.dev,%s" % GROUP,
]
BACKUP = ROOT / "settings-backup-3110" / "opencode-pre-patch"


def patch(path: Path, backup_sub: str) -> str:
    with open(path, "r", encoding="utf-8", newline="") as fh:
        text = fh.read()
    if "DOMAIN-SUFFIX,opencode.ai" in text:
        return "skip"
    lines = text.splitlines(keepends=True)
    idx = None
    for i, line in enumerate(lines):
        if line.strip() == "rules:":
            idx = i
            break
    if idx is None:
        return "no-rules"

    dst = BACKUP / backup_sub
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, dst)

    nl = "\r\n" if lines[idx].endswith("\r\n") else "\n"
    lines[idx + 1:idx + 1] = [rule + nl for rule in RULES]
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write("".join(lines))
    return "patched"


def main() -> int:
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

    counts = {"patched": 0, "skip": 0, "no-rules": 0}
    for path, sub in targets:
        try:
            status = patch(path, sub)
        except Exception as exc:  # locked/readonly profile must not abort the rest
            print("ERROR", path, exc)
            continue
        counts[status] += 1
        print("%-8s %s" % (status, path))

    print("summary:", counts)
    bad = []
    for path, _ in targets:
        try:
            yaml.safe_load(path.read_text("utf-8"))
        except Exception as exc:
            bad.append((path, str(exc)[:100]))
    print("yaml errors:", bad or "none")
    return 0 if not bad else 1


if __name__ == "__main__":
    raise SystemExit(main())
