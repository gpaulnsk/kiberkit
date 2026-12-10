#!/usr/bin/env python3
"""Add short download routes (/c4, /stopold) to the Caddy site."""

import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "/etc/caddy/Caddyfile")
text = path.read_text(encoding="utf-8")

routes = [
    ("/c4", "/mini/pilot/c4.zip"),
    ("/c4/", "/mini/pilot/c4.zip"),
    ("/mini/c4", "/mini/pilot/c4.zip"),
    ("/mini/c4/", "/mini/pilot/c4.zip"),
    ("/stopold", "/mini/pilot/stopold.zip"),
    ("/stopold/", "/mini/pilot/stopold.zip"),
    ("/mini/stopold", "/mini/pilot/stopold.zip"),
    ("/mini/stopold/", "/mini/pilot/stopold.zip"),
    ("/report", "/mini/pilot/report.zip"),
    ("/report/", "/mini/pilot/report.zip"),
    ("/mini/report", "/mini/pilot/report.zip"),
    ("/mini/report/", "/mini/pilot/report.zip"),
]
missing = [
    (route, target)
    for route, target in routes
    if not re.search(r"(?m)^[ \t]*redir " + re.escape(route) + r"[ \t]", text)
]
if not missing:
    print("already-present")
    raise SystemExit(0)

pattern = re.compile(r"(?m)^([ \t]*)redir /mini /mini/ 308[ \t]*$")


def repl(match):
    indent = match.group(1)
    block = ""
    for route, target in missing:
        block += indent + "redir " + route + " " + target + " 302\n"
    return block + match.group(0)


new, count = pattern.subn(repl, text, count=1)
if count != 1:
    print("mini redirect marker not found", file=sys.stderr)
    raise SystemExit(1)
path.write_text(new, encoding="utf-8", newline="\n")
print("patched: " + ",".join(r for r, _ in missing))
