#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""remove_xray.py - drop the Xray/VLESS nodes from the kit profiles.

We do not use the Xray fallback (its ports are closed on the ISP), so the node
only adds size and confusion. Removes:
  - proxies with type vless (or names starting with Xray_REALITY)
  - their names from proxy-groups members
Idempotent, keeps the WG node and the rules untouched.
Backups: settings-backup-3110/xray-removed-<date>/
"""

from __future__ import annotations

import os
import shutil
import sys
from datetime import datetime
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
BACKUP = ROOT / "settings-backup-3110" / ("xray-removed-" + datetime.now().strftime("%Y%m%d"))


def drop(path: Path, sub: str, write: bool) -> str:
    text = path.read_text(encoding="utf-8")
    cfg = yaml.safe_load(text)
    proxies = cfg.get("proxies") or []
    xray_names = {p.get("name") for p in proxies
                  if p.get("type") == "vless" or str(p.get("name", "")).startswith("Xray_REALITY")}
    if not xray_names:
        return "skip"
    if not write:
        return "would-remove:%d" % len(xray_names)
    BACKUP.mkdir(parents=True, exist_ok=True)
    dst = BACKUP / sub
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, dst)
    cfg["proxies"] = [p for p in proxies if p.get("name") not in xray_names]
    for g in cfg.get("proxy-groups") or []:
        members = g.get("proxies") or []
        g["proxies"] = [m for m in members if m not in xray_names]
    path.write_text(yaml.safe_dump(cfg, allow_unicode=True, sort_keys=False,
                                   default_flow_style=False, width=4096),
                    encoding="utf-8", newline="")
    return "removed:%d" % len(xray_names)


def main() -> int:
    write = "--write" in sys.argv
    targets: list[tuple[Path, str]] = []
    for prof in sorted((ROOT / "kiberkit" / "configs").glob("client*/profiles/*.yaml")):
        targets.append((prof, "kit/%s-%s" % (prof.parent.parent.name, prof.name)))
    appdata = os.environ.get("APPDATA")
    if appdata:
        for prof in sorted((Path(appdata) / "KiberportalX" / "profiles").glob("*.yaml")):
            targets.append((prof, "installed/%s" % prof.name))

    counts: dict[str, int] = {}
    for path, sub in targets:
        try:
            status = drop(path, sub, write)
        except Exception as exc:  # noqa: BLE001
            print("ERROR", path, exc)
            continue
        key = status.split(":")[0]
        counts[key] = counts.get(key, 0) + 1
        print("%-16s %s" % (status, path))
    print("summary:", counts, "| write:", write)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
