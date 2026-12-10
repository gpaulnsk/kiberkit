#!/usr/bin/env python3
"""Add public /api/v2 client routes before the legacy /api/* proxy."""

import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "/etc/caddy/Caddyfile")
text = path.read_text(encoding="utf-8")
if "/api/v2/request" in text:
    print("already-present")
    raise SystemExit(0)

pattern = re.compile(r"(?m)^([ \t]*)reverse_proxy /api/\* 127\.0\.0\.1:8099[ \t]*$")


def repl(match):
    indent = match.group(1)
    block = (
        indent + "handle /api/v2/request* {\n"
        + indent + "\treverse_proxy 127.0.0.1:8098\n"
        + indent + "}\n"
        + indent + "handle /api/v2/state {\n"
        + indent + "\treverse_proxy 127.0.0.1:8098\n"
        + indent + "}\n"
        + indent + "handle /api/v2/report {\n"
        + indent + "\treverse_proxy 127.0.0.1:8098\n"
        + indent + "}\n"
    )
    return block + match.group(0)


new, count = pattern.subn(repl, text, count=1)
if count != 1:
    print("legacy proxy marker not found", file=sys.stderr)
    raise SystemExit(1)
path.write_text(new, encoding="utf-8", newline="\n")
print("patched")
