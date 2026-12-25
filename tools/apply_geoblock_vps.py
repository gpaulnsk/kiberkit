#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Route all non-Russian-geolocation resources through the Sweden VPS."""

from __future__ import annotations

import os
import shutil
import time
from pathlib import Path

ROOT = Path(r"C:\OpenCode\Kiberkit-Mini")
APP = Path(os.environ["APPDATA"]) / "Kiberkit" / "Client"
TARGETS = [
    (ROOT / "rules" / "base.yaml", False),
    (ROOT / "server" / "profile.full.template.yaml", False),
    (APP / "configs" / "paul-pc" / "profiles" / "paul-pc.yaml", True),
    (APP / "data" / "runtime.yaml", True),
]

CONVERT = {
    "  - DOMAIN-SUFFIX,oculus.com,DIRECT": "  - DOMAIN-SUFFIX,oculus.com,ChatGPT-Швеция",
    "  - DOMAIN-SUFFIX,notebooklm.google,DIRECT": "  - DOMAIN-SUFFIX,notebooklm.google,ChatGPT-Швеция",
    "  - DOMAIN-SUFFIX,notebooklm.google.com,DIRECT": "  - DOMAIN-SUFFIX,notebooklm.google.com,ChatGPT-Швеция",
}
REMOVE = {
    "  - RULE-SET,category-geoblock-ru,DIRECT",
    "  - RULE-SET,category-geoblock-ru,ChatGPT-Швеция",
    "  - RULE-SET,ai,ChatGPT-Швеция",
}
ANCHOR = "  - RULE-SET,private-domains,DIRECT"
INSERT = [
    "  - RULE-SET,category-geoblock-ru,ChatGPT-Швеция",
    "  - RULE-SET,ai,ChatGPT-Швеция",
]

stamp = time.strftime("%Y%m%d-%H%M%S")
for path, make_backup in TARGETS:
    raw = path.read_text(encoding="utf-8")
    nl = "\r\n" if raw.count("\r\n") > raw.count("\n") / 2 else "\n"
    lines = [ln.rstrip("\r\n") for ln in raw.splitlines()]
    converted = 0
    for i, line in enumerate(lines):
        if line in CONVERT:
            lines[i] = CONVERT[line]
            converted += 1
    removed = 0
    kept = []
    for line in lines:
        if line in REMOVE:
            removed += 1
        else:
            kept.append(line)
    lines = kept
    anchor_idx = [i for i, ln in enumerate(lines) if ln == ANCHOR]
    if len(anchor_idx) != 1:
        raise SystemExit(f"{path}: expected one anchor {ANCHOR!r}, got {len(anchor_idx)}")
    idx = anchor_idx[0]
    lines[idx + 1:idx + 1] = INSERT
    new_text = nl.join(lines) + nl
    if make_backup:
        backup = path.with_name(path.name + f".bak-geoblock-vps-{stamp}")
        shutil.copy2(path, backup)
        print(f"backup: {backup}")
    path.write_bytes(new_text.encode("utf-8"))
    print(f"{path.name}: converted={converted}, moved_rule_lines={removed}, inserted={len(INSERT)}")
