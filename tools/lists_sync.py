#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""lists_sync.py - keep the verified-resource lists in sync with reality.

What it does, in one pass:
  1. collects candidate domains: tools/lists/*.txt sources + rule-provider files
     + the built-in NO-RU-IP group + everything already in the registry;
  2. verifies each domain with the real routes, in order:
       kit proxy 127.0.0.1:7890  ->  ISP direct (--noproxy)  ->  VPS over ssh
     (a domain is only classified after these checks, not from stale memory);
  3. writes a durable registry (tools/lists/registry.csv) and regenerates:
       tools/lists/verified-ok.txt    reachable through the kit as-is
       tools/lists/verified-vps.txt   reachable only via VPS (rule required)
       tools/lists/unavailable.txt    no route works right now
       tools/lists/registry.md        human summary + counters
  4. prints the diff against the previous registry: new, recovered, lost.

Optional: --apply patches the profiles for registry rows whose route is `vps`
but which have no rule yet (calls tools/add_vps_domains.py, idempotent).

Usage
  python tools/lists_sync.py                 # full sweep, write lists
  python tools/lists_sync.py --limit 300     # quick partial sweep
  python tools/lists_sync.py --apply         # sweep + patch missing VPS rules
  python tools/lists_sync.py --report        # no checks, just re-render lists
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
import time
from datetime import datetime, timezone
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = Path(__file__).resolve().parent.parent
LISTS = ROOT / "tools" / "lists"
RULES = Path(os.path.expandvars(r"%APPDATA%\KiberportalX\profiles\providers\1791922948349\rules"))
REGISTRY = LISTS / "registry.csv"
PROXY = "http://127.0.0.1:7890"
SSH = ["ssh", "-T", "-o", "ConnectTimeout=15", "root@46.226.165.226"]
SOURCES = ("whitelist.txt", "category-ru.txt", "category-geoblock-ru.txt")
DOMAIN_RE = re.compile(r"^[a-z0-9][a-z0-9.-]+\.[a-z]{2,}$")

NO_RU_IP = [
    "chatgpt.com", "openai.com", "claude.ai", "anthropic.com", "gemini.google.com",
    "aistudio.google.com", "grok.com", "x.ai", "perplexity.ai", "poe.com", "character.ai",
    "huggingface.co", "duolingo.com", "netflix.com", "spotify.com", "paypal.com", "stripe.com",
    "epicgames.com", "roblox.com", "zoom.us", "discord.com", "x.com", "reddit.com",
    "linkedin.com", "facebook.com", "instagram.com", "archive.org", "signal.org",
    "youtube.com", "twitch.tv",
]


# ---------------------------------------------------------------- collection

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
        m = re.match(r"^-\s+(?:DOMAIN-SUFFIX|DOMAIN),([^,\s]+)", t)
        if m:
            token = m.group(1).lower().lstrip("+.")
            if "." in token:
                out.add(token)
            continue
        m = re.match(r"^-\s+'?([a-z0-9][a-z0-9.-]+\.[a-z]{2,})'?$", t)
        if m:
            out.add(m.group(1).lower())
    return out


def existing_registry() -> dict[str, dict[str, str]]:
    if not REGISTRY.is_file():
        return {}
    with REGISTRY.open(encoding="utf-8", newline="") as fh:
        return {row["domain"]: row for row in csv.DictReader(fh)}


def candidates() -> tuple[dict[str, str], dict[str, str]]:
    """Return (domain -> group, domain -> source) for every known domain."""
    groups: dict[str, str] = {}
    srcs: dict[str, str] = {}

    def add(domains: set[str], group: str, src: str) -> None:
        for d in domains:
            groups.setdefault(d, group)
            srcs.setdefault(d, src)

    add(parse_plain(LISTS / "whitelist.txt") | parse_plain(LISTS / "category-ru.txt"), "RU-WHITE", "lists")
    add(parse_plain(LISTS / "category-geoblock-ru.txt"), "GEOBLOCK-RU", "lists")
    add({d.lower() for d in NO_RU_IP}, "NO-RU-IP", "builtin")
    if RULES.is_dir():
        rules: set[str] = set()
        for f in RULES.iterdir():
            if f.is_file():
                rules |= parse_rules(f)
        add(rules, "HODCA", "rules")
    for d, row in existing_registry().items():
        groups.setdefault(d, row.get("group", "?"))
        srcs.setdefault(d, "registry")
    return groups, srcs


# ---------------------------------------------------------------- checks

def curl_code(domain: str, use_proxy: bool, timeout: int) -> str:
    code = _curl_code_once(domain, use_proxy, timeout)
    if (not code.isdigit()) or code == "000":
        # subprocess curl without a console intermittently times out where the
        # same command in PowerShell succeeds; retry once through PowerShell.
        code2 = _ps_code(domain, use_proxy, timeout)
        if code2 not in ("000", "ERR"):
            return code2
    return code


def _ps_code(domain: str, use_proxy: bool, timeout: int) -> str:
    proxy_arg = ("-x http://127.0.0.1:7890" if use_proxy else "--noproxy *")
    ps = ("$c=(& curl.exe %s -sS -m %d -o NUL -w '%%{http_code}' 'https://%s/' 2>$null); "
          "if($c){$c}else{'000'}" % (proxy_arg, timeout, domain))
    p = subprocess.run(["powershell", "-NoProfile", "-Command", ps],
                       capture_output=True, text=True, errors="replace")
    return (p.stdout or "").strip() or "000"


def _curl_code_once(domain: str, use_proxy: bool, timeout: int) -> str:
    cmd = ["curl.exe", "-sS", "-L", "-m", str(timeout), "-o", "NUL", "-w", "%{http_code}"]
    cmd += ["-x", PROXY] if use_proxy else ["--noproxy", "*"]
    cmd.append("https://%s/" % domain)
    p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    err = (p.stderr or "").lower()
    out = (p.stdout or "").strip()
    if "schannel" in err or "ssl" in err or "handshake" in err:
        return "TLS"
    if "resolve" in err:
        return "DNS"
    if "timed out" in err or "timeout" in err:
        return "TO"
    return out if out.isdigit() and out != "000" else "ERR"


def vps_codes(domains: list[str], timeout: int) -> dict[str, str]:
    """Ask the VPS for HTTP codes: upload the list + probe script over scp.

    Do not feed the list through `ssh sh -s`: the shell reads its script from
    stdin, so any `cat` inside the script swallows the rest of the script.
    """
    if not domains:
        return {}
    local = ROOT / "artifacts" / "_vps_batch.txt"
    local.parent.mkdir(parents=True, exist_ok=True)
    local.write_text("".join(d + "\n" for d in domains), encoding="utf-8", newline="\n")
    probe = ROOT / "tools" / "vps_probe.sh"
    subprocess.run(["scp", "-q", str(probe), "root@46.226.165.226:/tmp/vps_probe.sh"], check=False)
    subprocess.run(["scp", "-q", str(local), "root@46.226.165.226:/tmp/vps_batch.txt"], check=False)
    p = subprocess.run(SSH + ["sh /tmp/vps_probe.sh /tmp/vps_batch.txt"],
                       capture_output=True, text=True, errors="replace")
    out: dict[str, str] = {}
    for line in (p.stdout or "").splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1].isdigit():
            out[parts[0]] = parts[1]
    return out


def alive(code: str) -> bool:
    return code.isdigit() and code != "000" and int(code) < 400


def classified(code: str) -> bool:
    """Host answered at all (any HTTP status) - so it is not a routing failure."""
    return code.isdigit() and code != "000"


# ---------------------------------------------------------------- main flow

def render(registry: dict[str, dict[str, str]], stamp: str) -> None:
    ok = sorted(d for d, r in registry.items() if r["route"] == "ok-proxy")
    vps = sorted(d for d, r in registry.items() if r["route"] == "vps")
    dead = sorted(d for d, r in registry.items() if r["route"] == "unavailable")

    (LISTS / "verified-ok.txt").write_text("".join(d + "\n" for d in ok), encoding="utf-8", newline="\n")
    (LISTS / "verified-vps.txt").write_text("".join(d + "\n" for d in vps), encoding="utf-8", newline="\n")
    (LISTS / "unavailable.txt").write_text("".join(d + "\n" for d in dead), encoding="utf-8", newline="\n")

    lines = [
        "# Реестр ресурсов (проверено %s)" % stamp,
        "",
        "| Класс | Файл | Доменов |",
        "|---|---|---|",
        "| работает через кит | `verified-ok.txt` | %d |" % len(ok),
        "| только через VPS (правило) | `verified-vps.txt` | %d |" % len(vps),
        "| недоступно всеми путями | `unavailable.txt` | %d |" % len(dead),
        "",
        "Полная таблица с кодами — `registry.csv`. Перепроверка — `python tools/lists_sync.py`.",
    ]
    (LISTS / "registry.md").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print("lists written: ok=%d vps=%d unavailable=%d" % (len(ok), len(vps), len(dead)))


def write_registry(registry: dict[str, dict[str, str]]) -> None:
    fields = ["domain", "group", "source", "route", "proxy", "direct", "vps", "checked_at"]
    with REGISTRY.open("w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        for d in sorted(registry):
            w.writerow({k: registry[d].get(k, "") for k in fields})


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--threads", type=int, default=24)
    ap.add_argument("--timeout", type=int, default=10)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--report", action="store_true")
    args = ap.parse_args()

    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%MZ")
    previous = existing_registry()
    groups, srcs = candidates()
    domains = sorted(groups)
    if args.limit:
        domains = domains[: args.limit]
    print("candidates: %d (registry had %d)" % (len(domains), len(previous)))

    registry: dict[str, dict[str, str]] = {}
    if args.report:
        registry = previous
    else:
        t0 = time.time()
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.threads) as ex:
            proxy = dict(zip(domains, ex.map(lambda d: curl_code(d, True, args.timeout), domains)))
        print("proxy phase: %.1f s, answered %d" % (time.time() - t0, sum(1 for v in proxy.values() if classified(v))))

        need_direct = [d for d in domains if not classified(proxy[d])]
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.threads) as ex:
            direct = dict(zip(need_direct, ex.map(lambda d: curl_code(d, False, args.timeout), need_direct)))
        print("direct phase: %d domains, answered %d" % (
            len(need_direct), sum(1 for v in direct.values() if classified(v))))

        need_vps = [d for d in need_direct if not classified(direct.get(d, "ERR"))]
        vps = vps_codes(need_vps, args.timeout)
        print("vps phase: %d domains, answered %d" % (
            len(need_vps), sum(1 for v in vps.values() if classified(v))))

        for d in domains:
            sp = proxy.get(d, "")
            if classified(sp):
                route = "ok-proxy" if alive(sp) else "ok-blocked"
            else:
                sd = direct.get(d, "")
                if classified(sd):
                    route = "direct-only" if alive(sd) else "ok-blocked"
                else:
                    sv = vps.get(d, "")
                    if classified(sv):
                        route = "vps"
                    else:
                        route = "unavailable"
            registry[d] = {
                "domain": d, "group": groups.get(d, "?"), "source": srcs.get(d, "?"),
                "route": route, "proxy": sp, "direct": direct.get(d, ""),
                "vps": vps.get(d, ""), "checked_at": stamp,
            }

    # diff against the previous registry
    changed = []
    for d, row in registry.items():
        old = previous.get(d, {}).get("route", "")
        if old != row["route"]:
            changed.append((d, old or "new", row["route"]))
    print("route changes: %d" % len(changed))
    for d, old, new in changed[:25]:
        print("  %-40s %-12s -> %s" % (d, old, new))

    if not args.report:
        write_registry(registry)
    render(registry, stamp)

    vps_missing = [d for d, r in registry.items() if r["route"] == "vps"]
    if vps_missing:
        active = subprocess.run(
            ["python", "-c",
             "import yaml,sys;c=yaml.safe_load(open(sys.argv[1],encoding='utf-8'));"
             "print('\\n'.join(r.split(',')[1] for r in c['rules'] if r.startswith('DOMAIN-SUFFIX')))",
             str(ROOT / "kiberkit" / "configs" / "client3" / "profiles" / "1791922948349.yaml")],
            capture_output=True, text=True, encoding="utf-8", errors="replace")
        ruled = {ln.strip().lower() for ln in (active.stdout or "").splitlines() if ln.strip()}
        missing = [d for d in vps_missing if d not in ruled]
        print("vps-route domains: %d, without rule: %d" % (len(vps_missing), len(missing)))
        if missing and args.apply:
            tmp = ROOT / "artifacts" / "vps_missing.txt"
            tmp.parent.mkdir(parents=True, exist_ok=True)
            tmp.write_text("".join("%s 200\n" % d for d in missing), encoding="utf-8", newline="\n")
            rc = subprocess.run(["python", str(ROOT / "tools" / "add_vps_domains.py"), str(tmp)],
                                cwd=str(ROOT)).returncode
            print("add_vps_domains rc=%d" % rc)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
