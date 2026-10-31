#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Add the matching Xray VLESS+REALITY node to every kit profile.

Mapping: WG clientN (3..22) -> Xray client N-2 (1..20).
Each kit profile gets one Xray proxy (same VPS, port 8443) and it is added to
the existing "ChatGPT-Швеция" select group, so the client can switch WG <-> Xray
in the app. The Xray node is taken verbatim from client-configs/clientM.yaml.

Idempotent. Backups: settings-backup-3110/xray-pre-patch/
"""
from __future__ import annotations

import shutil
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
KIT = ROOT / "kiberkit" / "configs"
XRAY = ROOT / "client-configs"
BACKUP = ROOT / "settings-backup-3110" / "xray-pre-patch"


def xray_node(m: int) -> str:
    text = (XRAY / f"client{m}.yaml").read_text("utf-8")
    lines = []
    for line in text.splitlines():
        if line.startswith("# vless://"):
            break
        if line.startswith("# Xray") or line.startswith("# mihomo"):
            continue
        lines.append(line)
    node = "\n".join(lines).strip("\n")
    if 'name: "Xray_REALITY_%d"' % m not in node:
        raise RuntimeError("unexpected xray node for client %d" % m)
    return node


def patch(profile: Path, m: int) -> str:
    text = profile.read_text("utf-8")
    if "Xray_REALITY_" in text:
        return "skip"
    node = xray_node(m)
    lines = text.splitlines(keepends=True)
    nl = "\r\n" if lines[0].endswith("\r\n") else "\n"

    # 1) insert the Xray proxy before proxy-groups:
    idx = next((i for i, line in enumerate(lines) if line.strip() == "proxy-groups:"), None)
    if idx is None:
        return "no-groups"
    block = [nl] + [line + nl for line in node.splitlines()] + [nl]
    lines[idx:idx] = block

    # 2) add it to the ChatGPT group's proxies list (not to the proxy definition)
    start = None
    for i, line in enumerate(lines):
        if line.strip() == "- name: ChatGPT-Швеция":
            start = i
            break
    if start is None:
        return "no-groups"

    j = start + 1
    while j < len(lines) and lines[j].strip() != "proxies:":
        j += 1
    if j >= len(lines):
        return "no-group-item"

    added = False
    for k in range(j + 1, len(lines)):
        stripped = lines[k].strip()
        if stripped.startswith("- "):
            indent = lines[k][: len(lines[k]) - len(lines[k].lstrip())]
            lines.insert(k + 1, indent + '- "Xray_REALITY_%d"' % m + nl)
            added = True
            break
    if not added:
        return "no-group-item"

    dst = BACKUP / ("%s.yaml" % profile.parent.parent.name)
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(profile, dst)
    profile.write_text("".join(lines), "utf-8", newline="")
    return "patched"


def main() -> int:
    counts = {"patched": 0, "skip": 0, "no-groups": 0, "no-group-item": 0}
    for n in range(3, 23):
        prof = next((KIT / f"client{n}" / "profiles").glob("*.yaml"))
        status = patch(prof, n - 2)
        counts[status] += 1
        print("%-12s %s" % (status, prof))

    bad = []
    for n in range(3, 23):
        prof = next((KIT / f"client{n}" / "profiles").glob("*.yaml"))
        data = yaml.safe_load(prof.read_text("utf-8"))
        names = [p.get("name") for p in data.get("proxies", [])]
        groups = {g.get("name"): g.get("proxies", []) for g in data.get("proxy-groups", [])}
        if not any(str(x).startswith("Xray_REALITY_") for x in names):
            bad.append((n, "proxy-missing"))
        if not any(str(x).startswith("Xray_REALITY_") for x in groups.get("ChatGPT-Швеция", [])):
            bad.append((n, "group-missing"))
    print("summary:", counts)
    print("verify:", bad or "OK")
    return 0 if not bad else 1


if __name__ == "__main__":
    raise SystemExit(main())
