#!/usr/bin/env python3
"""Add the /mini/ route to the Caddy site (one-time, idempotent).

Backs up /etc/caddy/Caddyfile, validates and reloads Caddy. On any failure
the backup is restored and Caddy is reloaded again.
"""

import os
import shutil
import subprocess
import sys
import time

CADDYFILE = "/etc/caddy/Caddyfile"
DOCROOT = "/var/www/mini"
MARKER = "handle_path /mini/*"
ANCHOR = "\treverse_proxy /api/* 127.0.0.1:8099"

BLOCK = """\t# Kiberkit Mini site (/mini/)
\tredir /mini /mini/ 308
\thandle_path /mini/* {
\t\troot * /var/www/mini
\t\tfile_server
\t}

"""


def run(cmd):
    return subprocess.run(cmd, shell=True, text=True, capture_output=True)


def main() -> int:
    os.makedirs(DOCROOT, exist_ok=True)
    run("chown caddy:caddy %s 2>/dev/null" % DOCROOT)

    with open(CADDYFILE, "r", encoding="utf-8") as f:
        text = f.read()

    if MARKER in text:
        print("CADDY_MINI=ALREADY")
        return 0

    if ANCHOR not in text:
        print("CADDY_MINI=NO_ANCHOR")
        return 2

    backup = CADDYFILE + ".bak-mini-" + time.strftime("%Y%m%d-%H%M%S")
    shutil.copy2(CADDYFILE, backup)
    new_text = text.replace(ANCHOR, BLOCK + ANCHOR, 1)
    with open(CADDYFILE, "w", encoding="utf-8") as f:
        f.write(new_text)

    v = run("caddy validate --config %s" % CADDYFILE)
    if v.returncode != 0:
        shutil.copy2(backup, CADDYFILE)
        print("CADDY_MINI=VALIDATE_FAIL")
        print(v.stdout)
        print(v.stderr)
        return 3

    r = run("systemctl reload caddy")
    if r.returncode != 0:
        shutil.copy2(backup, CADDYFILE)
        run("systemctl reload caddy")
        print("CADDY_MINI=RELOAD_FAIL")
        print(r.stderr)
        return 4

    print("CADDY_MINI=OK")
    print("backup=" + backup)
    return 0


if __name__ == "__main__":
    sys.exit(main())
