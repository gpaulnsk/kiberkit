#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""add_live_rule.py - add a routing rule to the LIVE kiberkit profile in %APPDATA%.

The owner's machine uses an installed KiberportalX (slot 1), whose profile is not
part of kiberkit\\configs. This tool inserts one rule line into:
  %APPDATA%\\KiberportalX\\profiles\\*.yaml   (profile read by the GUI)
  %APPDATA%\\KiberportalX\\config.yaml       (view config, if it has rules)
after the models.dev anchor (AI rules stay first), or right after `rules:`.

Usage:
  python tools\\add_live_rule.py DOMAIN-SUFFIX,nails-mag.ru,DIRECT
  python tools\\add_live_rule.py --check
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

DEFAULT = "DOMAIN-SUFFIX,nails-mag.ru,DIRECT"
ANCHOR = "DOMAIN-SUFFIX,models.dev"
APP = Path(os.environ["APPDATA"]) / "KiberportalX"


def targets() -> list[Path]:
    out = sorted((APP / "profiles").glob("*.yaml"))
    view = APP / "config.yaml"
    if view.is_file():
        out.append(view)
    return out


def has_rule(path: Path, rule: str) -> bool:
    try:
        return rule in path.read_text(encoding="utf-8")
    except Exception:
        return False


def patch(path: Path, rule: str) -> str:
    text = path.read_text(encoding="utf-8")
    if rule in text:
        return "exists"
    lines = text.splitlines()
    out: list[str] = []
    done = False
    for line in lines:
        out.append(line)
        if not done and ANCHOR in line:
            out.append("  - " + rule)
            done = True
    if not done:
        for i, line in enumerate(out):
            if line.strip() == "rules:":
                out.insert(i + 1, "  - " + rule)
                done = True
                break
    if not done:
        return "no rules:"
    path.write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")
    return "patched"


def main(argv: list[str]) -> int:
    check = "--check" in argv
    rule = next((a for a in argv if not a.startswith("--")), DEFAULT)
    files = targets()
    if not files:
        print("no live profiles in %s" % APP)
        return 1
    rc = 0
    for path in files:
        if check:
            print("%-28s %s" % (path.name, "has rule" if has_rule(path, rule) else "NO rule"))
            continue
        result = patch(path, rule)
        print("%-28s %s" % (path.name, result))
        if result in ("no rules:",):
            rc = 1
    return rc


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
