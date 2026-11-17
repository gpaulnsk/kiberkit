#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check_domains_avail.py - check whether a name is free in several TLDs via RDAP.

RDAP returns 404 for an unregistered domain, 200 for a registered one.
This is a registry answer, not a guess based on DNS.
"""

from __future__ import annotations

import concurrent.futures
import io
import json
import sys
import urllib.error
import urllib.request

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

NAME = "kiberkit"
TLDS = ["ru", "com", "net", "org", "io", "dev", "app", "xyz", "site", "online",
        "tech", "space", "fun", "store", "cloud", "pro", "cc", "me", "su", "top"]
BOOTSTRAP = "https://rdap.org/domain/%s"


def check(tld: str) -> tuple[str, str]:
    domain = "%s.%s" % (NAME, tld)
    req = urllib.request.Request(BOOTSTRAP % domain, headers={"Accept": "application/rdap+json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8", "replace"))
        status = data.get("status") or []
        events = {e.get("eventAction"): e.get("eventDate") for e in data.get("events", [])}
        return domain, "TAKEN" + (" [%s]" % ",".join(status) if status else "") + " exp=" + str(events.get("expiration", "?"))
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return domain, "FREE"
        return domain, "HTTP %d" % exc.code
    except Exception as exc:  # noqa: BLE001
        return domain, "ERR %s" % str(exc)[:40]


def main() -> int:
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        rows = list(ex.map(check, TLDS))
    for domain, status in rows:
        print("%-18s %s" % (domain, status))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
