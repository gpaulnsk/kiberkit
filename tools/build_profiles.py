#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_profiles.py - build kit profiles from rules/base.yaml (staging only).

The rules live in `rules/base.yaml` (git, edited anywhere). The private keys and
WG/Xray nodes stay in `kiberkit/configs/clientN` (gitignored). This script merges
the rules into copies of each client profile and writes them to
`build/profiles/clientN/` - the live configs are NOT touched until
`tools/promote_profiles.ps1` is run.

Usage:
    python tools/build_profiles.py                 # dry-run, report only
    python tools/build_profiles.py --write         # write build/profiles
    python tools/build_profiles.py --verify        # check build against base
    python tools/build_profiles.py --client 22     # one client (any mode)
"""

from __future__ import annotations

import re

import argparse
import json
import shutil
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "rules" / "base.yaml"
SRC = ROOT / "kiberkit" / "configs"
OUT = ROOT / "build" / "profiles"


def load_base() -> list[str]:
    data = yaml.safe_load(BASE.read_text(encoding="utf-8"))
    rules = data.get("rules") if isinstance(data, dict) else None
    if not isinstance(rules, list) or not rules:
        raise SystemExit("rules/base.yaml: no 'rules:' list")
    return [str(r) for r in rules]


def clients(only: int | None) -> list[Path]:
    items = sorted(p for p in SRC.glob("client*") if p.is_dir())
    if only is not None:
        items = [p for p in items if p.name == "client%d" % only]
    return items


def profile_file(folder: Path) -> Path | None:
    found = sorted((folder / "profiles").glob("*.yaml"))
    return found[0] if len(found) == 1 else None


def build_one(folder: Path, rules: list[str], write: bool) -> dict:
    prof = profile_file(folder)
    if prof is None:
        return {"client": folder.name, "status": "no-profile"}
    cfg = yaml.safe_load(prof.read_text(encoding="utf-8"))
    if not isinstance(cfg, dict):
        return {"client": folder.name, "status": "bad-yaml"}

    keys_before = {
        "proxies": len(cfg.get("proxies") or []),
        "groups": len(cfg.get("proxy-groups") or []),
        "mixed-port": cfg.get("mixed-port"),
        "wg_ip": next((p.get("ip") for p in (cfg.get("proxies") or [])
                       if p.get("type") == "wireguard"), None),
    }
    cfg["rules"] = rules
    text = yaml.safe_dump(cfg, allow_unicode=True, sort_keys=False,
                          default_flow_style=False, width=4096)
    if write:
        dst = OUT / folder.name / "profiles"
        dst.mkdir(parents=True, exist_ok=True)
        (dst / prof.name).write_text(text, encoding="utf-8", newline="")
        prefs = folder / "shared_preferences.json"
        if prefs.is_file():
            dst_prefs = OUT / folder.name / "shared_preferences.json"
            shutil.copy2(prefs, dst_prefs)
            txt = dst_prefs.read_text(encoding="utf-8")
            txt = re.sub(r'\\"autoLaunch\\"\s*:\s*true',
                         lambda m: '\\"autoLaunch\\":false', txt)
            txt = re.sub(r'\\"silentLaunch\\"\s*:\s*false',
                         lambda m: '\\"silentLaunch\\":true', txt)
            txt = re.sub(r'"flutter\.autoLaunch"\s*:\s*true',
                         lambda m: '"flutter.autoLaunch":false', txt)
            txt = re.sub(r'"flutter\.silentLaunch"\s*:\s*false',
                         lambda m: '"flutter.silentLaunch":true', txt)
            dst_prefs.write_text(txt, encoding="utf-8", newline="")
    return {"client": folder.name, "status": "built" if write else "dry-run",
            "rules": len(rules), **keys_before, "file": prof.name}


def verify(rules: list[str]) -> int:
    bad = []
    for folder in clients(None):
        prof = OUT / folder.name / "profiles"
        found = sorted(prof.glob("*.yaml")) if prof.is_dir() else []
        if not found:
            bad.append((folder.name, "not built"))
            continue
        cfg = yaml.safe_load(found[0].read_text(encoding="utf-8"))
        got = cfg.get("rules") or []
        if got != rules:
            bad.append((folder.name, "rules differ: %d vs %d" % (len(got), len(rules))))
            continue
        if not any(p.get("type") == "wireguard" for p in (cfg.get("proxies") or [])):
            bad.append((folder.name, "wireguard node lost"))
    print("verify: %d built, %d problem(s)" % (len(clients(None)), len(bad)))
    for name, problem in bad:
        print("  %-10s %s" % (name, problem))
    return 0 if not bad else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--client", type=int)
    args = ap.parse_args()

    rules = load_base()
    print("rules/base.yaml: %d rules" % len(rules))

    if args.verify:
        return verify(rules)

    total = 0
    for folder in clients(args.client):
        info = build_one(folder, rules, args.write)
        total += 1
        print("  %-10s %-8s rules=%s wg_ip=%s" % (
            info["client"], info["status"], info.get("rules", "-"), info.get("wg_ip", "-")))
    print("%s: %d client(s)" % ("written to build/profiles" if args.write else "dry-run", total))
    if not args.write:
        print("use --write to produce build/profiles, then tools\\promote_profiles.ps1")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
