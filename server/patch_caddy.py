#!/usr/bin/env python3
"""Add public /api/v2 routes (and admin API behind token) to a Caddyfile."""
import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "/etc/caddy/Caddyfile")
text = path.read_text(encoding="utf-8")
changed = False

if "/api/v2/admin/" not in text:
    marker = re.search(r"(?m)^([ \t]*)handle /api/v2/request\*", text)
    if marker:
        indent = marker.group(1)
        admin_block = indent + "handle /api/v2/admin/* {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
        text = text[:marker.start()] + admin_block + text[marker.start():]
        changed = True
    else:
        legacy = re.search(r"(?m)^([ \t]*)reverse_proxy /api/\* 127\.0\.0\.1:8099[ \t]*$", text)
        if legacy:
            indent = legacy.group(1)
            block = (
                indent + "handle /api/v2/admin/* {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
                + indent + "handle /api/v2/request* {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
                + indent + "handle /api/v2/state {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
                + indent + "handle /api/v2/report {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
            )
            text = text[:legacy.start()] + block + text[legacy.start():]
            changed = True

def ensure_handle(text, route, marker="handle /api/v2/request*"):
    if ("handle " + route) in text or ("reverse_proxy " + route) in text:
        return text
    m = re.search(r"(?m)^([ \t]*)" + re.escape(marker), text)
    if m:
        indent = m.group(1)
        block = indent + "handle " + route + " {\n" + indent + "\treverse_proxy 127.0.0.1:8098\n" + indent + "}\n"
        return text[:m.start()] + block + text[m.start():]
    return text

for _route in ("/api/v2/info", "/api/v2/client/*", "/join*"):
    _old = text
    text = ensure_handle(text, _route)
    if text != _old:
        changed = True

if "/api/v2/request" not in text:
    # fresh Caddyfile: insert into the last site block before file_server or closing brace
    lines = text.splitlines()
    insert_at = None
    for i, line in enumerate(lines):
        if line.strip() == "file_server":
            insert_at = i
            break
    if insert_at is None:
        for i in range(len(lines) - 1, -1, -1):
            if lines[i].strip() == "}":
                insert_at = i
                break
    if insert_at is None:
        print("no site block found in Caddyfile", file=sys.stderr)
        raise SystemExit(1)
    block = [
        "\thandle /api/v2/admin/* {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /api/v2/request* {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /api/v2/state {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /api/v2/report {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /api/v2/info {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /api/v2/client/* {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
        "\thandle /join* {",
        "\t\treverse_proxy 127.0.0.1:8098",
        "\t}",
    ]
    lines[insert_at:insert_at] = block
    text = "\n".join(lines) + "\n"
    changed = True

if changed:
    path.write_text(text, encoding="utf-8", newline="\n")
    print("patched")
else:
    print("already-present")
