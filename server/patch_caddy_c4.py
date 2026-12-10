#!/usr/bin/env python3
"""Add short /c4 and forgiving /mini/c4 download routes to the Caddy site."""

import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "/etc/caddy/Caddyfile")
text = path.read_text(encoding="utf-8")

routes = [
    "/c4",
    "/c4/",
    "/mini/c4",
    "/mini/c4/",
]
missing = [r for r in routes if not re.search(r"(?m)^[ \t]*redir " + re.escape(r) + r"[ \t]", text)]
if not missing:
    print("already-present")
    raise SystemExit(0)

pattern = re.compile(r"(?m)^([ \t]*)redir /mini /mini/ 308[ \t]*$")


def repl(match):
    indent = match.group(1)
    block = ""
    for route in routes:
        if route in missing:
            block += indent + "redir " + route + " /mini/pilot/c4.zip 302\n"
    return block + match.group(0)


new, count = pattern.subn(repl, text, count=1)
if count != 1:
    print("mini redirect marker not found", file=sys.stderr)
    raise SystemExit(1)
path.write_text(new, encoding="utf-8", newline="\n")
print("patched: " + ",".join(missing))
