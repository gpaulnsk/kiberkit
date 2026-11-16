#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""probe_egegesh.py - inspect the egegesh.ru page for video/CDN hosts.

Fetches the page directly (the site works on the ISP path), extracts every host
and every URL that looks like a stream (m3u8 / mp4 / stream / camera / embed),
then probes the distinct hosts on three routes: kit proxy, direct, VPS.
"""

from __future__ import annotations

import collections
import io
import re
import subprocess
import sys

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

SITE = "https://egegesh.ru/"
PROXY = "http://127.0.0.1:7890"
SSH = ["ssh", "-T", "-o", "ConnectTimeout=12", "root@46.226.165.226"]


def curl(url: str, proxy: bool, timeout: int = 15) -> str:
    cmd = ["curl.exe", "-sS", "-L", "-m", str(timeout), "-o", "NUL", "-w", "%{http_code}"]
    cmd += ["-x", PROXY] if proxy else ["--noproxy", "*"]
    cmd.append(url)
    p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    out = (p.stdout or "").strip()
    return out if out.isdigit() else "000"


def fetch(url: str) -> str:
    p = subprocess.run(["curl.exe", "--noproxy", "*", "-sS", "-L", "-m", "25", url],
                       capture_output=True, text=True, errors="replace")
    return p.stdout or ""


def main() -> int:
    html = fetch(SITE)
    print("page bytes:", len(html))
    hosts = collections.Counter(re.findall(r"https?://([A-Za-z0-9._\-]+)", html))
    print("hosts:", hosts.most_common(15))

    video = set()
    for kw in ("m3u8", "stream", "camera", "video", "embed", "player", "cam_"):
        for m in re.findall(r"[\"'\s(]([^\"'()\s]*%s[^\"'()\s]*)" % kw, html, re.I):
            if len(m) > 4 and not m.startswith("data:"):
                video.add(m.strip(","))
    print("video-ish refs:", len(video))
    for v in sorted(video)[:25]:
        print("  ", v[:160])

    targets = sorted({h for h, _ in hosts.most_common(15)} | {"egegesh.ru"})
    print("\nroute matrix:")
    for h in targets:
        p = curl("https://%s/" % h, True)
        d = curl("https://%s/" % h, False)
        print("  %-32s proxy=%-4s direct=%-4s" % (h, p, d))

    if targets:
        script = "\n".join('printf "%s "; curl -sS -L -m 12 -o /dev/null -w "%%{http_code}\\n" https://%s/ 2>/dev/null || echo ERR' % (h, h) for h in targets)
        p = subprocess.run(SSH + ["sh -s"], input=script, capture_output=True, text=True, errors="replace")
        print("\nVPS:", " ".join((p.stdout or "").split()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
