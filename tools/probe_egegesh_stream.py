#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""probe_egegesh_stream.py - find the actual stream endpoints behind egegesh.ru.

Fetches /online/ (camera list page) and the player script, then prints every
URL that looks like media (m3u8, mp4, rtmp, hls, ts, stream) and every host
that appears in those pages.
"""

from __future__ import annotations

import collections
import io
import re
import subprocess
import sys

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PAGES = [
    "https://egegesh.ru/online/",
    "https://egegesh.ru/map/",
    "https://static.egegesh.ru/static/scripts/playerjs-egegeshru-ver3-original-22.3.3.js",
]


def fetch(url: str) -> str:
    p = subprocess.run(["curl.exe", "--noproxy", "*", "-sS", "-L", "-m", "25", url],
                       capture_output=True, text=True, errors="replace")
    return p.stdout or ""


def main() -> int:
    hosts: collections.Counter[str] = collections.Counter()
    media: set[str] = set()
    for url in PAGES:
        html = fetch(url)
        print("%-80s bytes=%d" % (url, len(html)))
        hosts.update(re.findall(r"https?://([A-Za-z0-9._\-]+)", html))
        for pat in (r"[\"']([^\"']*\.m3u8[^\"']*)", r"[\"']([^\"']*\.mp4[^\"']*)",
                    r"[\"']([^\"']*rtmp[^\"']*)", r"[\"']([^\"']*/hls/[^\"']*)",
                    r"[\"']([^\"']*stream[^\"']*\.(?:ts|m3u8|mp4)[^\"']*)"):
            for m in re.findall(pat, html, re.I):
                if len(m) > 5:
                    media.add(m)
    print("\nall hosts:", hosts.most_common(20))
    print("\nmedia refs:", len(media))
    for m in sorted(media)[:40]:
        print("  ", m[:200])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
