#!/usr/bin/env python3
"""Add short /c4 download route to the Caddy site."""

import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "/etc/caddy/Caddyfile")
text = path.read_text(encoding="utf-8")
if re.search(r"(?m)^[ \t]*redir /c4[ \t]", text):
    print("already-present")
    raise SystemExit(0)

pattern = re.compile(r"(?m)^([ \t]*)redir /mini /mini/ 308[ \t]*$")


def repl(match):
    indent = match.group(1)
    return (
        indent + "redir /c4 /mini/pilot/c4.zip 302\n"
        + indent + "redir /c4/ /mini/pilot/c4.zip 302\n"
        + match.group(0)
    )


new, count = pattern.subn(repl, text, count=1)
if count != 1:
    print("mini redirect marker not found", file=sys.stderr)
    raise SystemExit(1)
path.write_text(new, encoding="utf-8", newline="\n")
print("patched")
