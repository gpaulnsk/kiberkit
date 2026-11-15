#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check_lists.py - full availability sweep over the VPN rule lists.

Sources
  tools/lists/whitelist.txt, category-ru.txt, category-geoblock-ru.txt
  %APPDATA%/KiberportalX/profiles/providers/1791922948349/rules/*  (rule-providers)
  NO-RU-IP / CURATED built-in groups from tools/mass_check.ps1

For every unique domain the script measures the HTTP code twice:
  proxy  - through the kit proxy 127.0.0.1:7890 (what the client actually gets)
  direct - with --noproxy (ISP path), only for domains that failed via proxy

Output: artifacts/list_check.csv and a summary per group.
Usage: python tools/check_lists.py [--threads 24] [--timeout 8]
"""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import io
import os
import re
import subprocess
import sys
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = Path(__file__).resolve().parent.parent
LISTS = ROOT / "tools" / "lists"
RULES = Path(os.path.expandvars(r"%APPDATA%\KiberportalX\profiles\providers\1791922948349\rules"))
OUT = ROOT / "artifacts" / "list_check.csv"
PROXY = "http://127.0.0.1:7890"

NO_RU_IP = [
    "chatgpt.com", "openai.com", "claude.ai", "anthropic.com", "gemini.google.com",
    "aistudio.google.com", "grok.com", "x.ai", "perplexity.ai", "poe.com", "character.ai",
    "huggingface.co", "duolingo.com", "netflix.com", "spotify.com", "paypal.com", "stripe.com",
    "epicgames.com", "roblox.com", "zoom.us", "discord.com", "x.com", "reddit.com",
    "linkedin.com", "facebook.com", "instagram.com", "archive.org", "signal.org",
    "youtube.com", "twitch.tv",
]

DOMAIN_RE = re.compile(r"^[a-z0-9][a-z0-9.-]+\.[a-z]{2,}$")


def parse_plain(path: Path) -> set[str]:
    out: set[str] = set()
    if not path.is_file():
        return out
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        t = line.strip()
        m = re.match(r"^(domain|full):(.+)$", t)
        if m:
            out.add(m.group(2).strip().lower())
        elif DOMAIN_RE.match(t):
            out.add(t.lower())
    return out


def parse_rules(path: Path) -> set[str]:
    out: set[str] = set()
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        t = line.strip()
        m = re.match(r"^-\s+(?:DOMAIN-SUFFIX|DOMAIN|DOMAIN-KEYWORD),([^,\s]+)", t)
        if m:
            token = m.group(1).lower().lstrip("+.")
            if "." in token:
                out.add(token)
            continue
        m = re.match(r"^-\s+'?([a-z0-9][a-z0-9.-]+\.[a-z]{2,})'?$", t)
        if m:
            out.add(m.group(1).lower())
    return out


def code(domain: str, use_proxy: bool, timeout: int) -> str:
    cmd = ["curl.exe", "-sS", "-L", "-m", str(timeout), "-o", "NUL", "-w", "%{http_code}"]
    cmd += ["-x", PROXY] if use_proxy else ["--noproxy", "*"]
    cmd.append("https://%s/" % domain)
    p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    err = (p.stderr or "").lower()
    out = (p.stdout or "").strip()
    if "schannel" in err or "ssl" in err or "handshake" in err:
        return "TLS"
    if "resolve" in err or "could not resolve" in err:
        return "DNS"
    if "timed out" in err or "timeout" in err:
        return "TO"
    return out if out.isdigit() and out != "000" else "ERR"


def ok(value: str) -> bool:
    return value.isdigit() and 100 <= int(value) < 400


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--threads", type=int, default=24)
    ap.add_argument("--timeout", type=int, default=8)
    args = ap.parse_args()

    groups: dict[str, set[str]] = {
        "RU-WHITE": parse_plain(LISTS / "whitelist.txt") | parse_plain(LISTS / "category-ru.txt"),
        "GEOBLOCK-RU": parse_plain(LISTS / "category-geoblock-ru.txt"),
        "NO-RU-IP": {d.lower() for d in NO_RU_IP},
    }
    rules: set[str] = set()
    if RULES.is_dir():
        for f in RULES.iterdir():
            if f.is_file():
                rules |= parse_rules(f)
    groups["HODCA"] = rules

    owner: dict[str, str] = {}
    for name, doms in groups.items():
        for d in doms:
            owner.setdefault(d, name)
    domains = sorted(owner)
    print("domains: %d (RU-WHITE %d, GEOBLOCK-RU %d, HODCA %d, NO-RU-IP %d)" % (
        len(domains), len(groups["RU-WHITE"]), len(groups["GEOBLOCK-RU"]),
        len(groups["HODCA"]), len(groups["NO-RU-IP"])))

    import time
    t0 = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.threads) as ex:
        proxied = dict(zip(domains, ex.map(lambda d: code(d, True, args.timeout), domains)))
    print("proxy phase done in %.1f s" % (time.time() - t0))

    failed = [d for d in domains if not ok(proxied[d])]
    print("proxy failures: %d; checking them directly" % len(failed))
    direct: dict[str, str] = {}
    if failed:
        t1 = time.time()
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.threads) as ex:
            direct = dict(zip(failed, ex.map(lambda d: code(d, False, args.timeout), failed)))
        print("direct phase done in %.1f s" % (time.time() - t1))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["domain", "group", "proxy", "direct_if_failed", "verdict"])
        for d in domains:
            p = proxied[d]
            di = direct.get(d, "")
            if ok(p):
                verdict = "ok-proxy"
            elif di and ok(di):
                verdict = "proxy-fail-direct-ok"
            elif di:
                verdict = "both-fail"
            else:
                verdict = "fail"
            w.writerow([d, owner[d], p, di, verdict])

    print("\nsummary per group:")
    for name in groups:
        rows = [d for d in domains if owner[d] == name]
        good = sum(1 for d in rows if ok(proxied[d]))
        dfix = sum(1 for d in rows if not ok(proxied[d]) and direct.get(d) and ok(direct[d]))
        print("  %-12s total=%d ok=%d proxy_fail_direct_ok=%d" % (name, len(rows), good, dfix))

    rep = [d for d in failed if direct.get(d) and ok(direct[d])]
    if rep:
        print("\nproxy fails but DIRECT works (%d) - routing candidates:" % len(rep))
        for d in rep[:40]:
            print("  %-40s %-12s proxy=%s direct=%s" % (d, owner[d], proxied[d], direct[d]))
    dead = [d for d in failed if not (direct.get(d) and ok(direct[d]))]
    if dead:
        print("\nstill failing both ways (%d), first 20:" % len(dead))
        for d in dead[:20]:
            print("  %-40s %-12s proxy=%s direct=%s" % (d, owner[d], proxied[d], direct.get(d, "")))

    print("\ncsv: %s" % OUT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
