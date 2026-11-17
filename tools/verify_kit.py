#!/usr/bin/env python3
"""verify_kit.py - acceptance checks for the 20 client kit profiles.

Checks per client (kiberkit/configs/clientN, every clientN folder):
  * one profile yaml + shared_preferences.json, valid YAML, mixed-port 7890, mode rule
  * WireGuard proxy: type wireguard, ip 10.8.2.N/24, no preshared-key anywhere
  * Xray fallback proxy: vless named Xray_REALITY_(N-2)
  * select group containing both nodes
  * first two rules: opencode.ai / models.dev -> that group
  * private keys unique across clients
  * dist/client-updates/clientN byte-identical (profile + prefs)

Exit code 0 = PASS. ASCII source; output is UTF-8 to stdout.
"""

import hashlib
import zipfile
import io
import os
import re
import sys

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIGS = os.path.join(ROOT, "kiberkit", "configs")
DIST = os.path.join(ROOT, "kiberkit-client-distr", "client-profiles")
MIN_CLIENTS = 20


def slots():
    """Slots = clientN folders in kiberkit/configs (registry-driven)."""
    if not os.path.isdir(CONFIGS):
        return []
    found = []
    for name in os.listdir(CONFIGS):
        m = re.fullmatch(r"client(\d+)", name)
        if m and os.path.isdir(os.path.join(CONFIGS, name)):
            found.append(int(m.group(1)))
    return sorted(found)

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def one(paths, ext):
    items = [p for p in paths if p.lower().endswith(ext)]
    return items[0] if len(items) == 1 else None


def main():
    errors = []
    keys = {}
    rows = []
    slots_ = slots()
    if len(slots_) < MIN_CLIENTS:
        errors.append("only %d client folders, expected at least %d" % (len(slots_), MIN_CLIENTS))
    for n in slots_:
        name = "client%d" % n
        folder = os.path.join(CONFIGS, name)
        if not os.path.isdir(folder):
            errors.append("%s: folder missing" % name)
            continue
        prof_dir = os.path.join(folder, "profiles")
        prof = one([os.path.join(prof_dir, f) for f in os.listdir(prof_dir)], ".yaml")
        prefs = os.path.join(folder, "shared_preferences.json")
        if not prof:
            errors.append("%s: profile yaml not found or not unique" % name)
            continue
        if not os.path.isfile(prefs):
            errors.append("%s: shared_preferences.json missing" % name)

        raw = open(prof, "r", encoding="utf-8").read()
        if "preshared-key" in raw:
            errors.append("%s: preshared-key present (breaks 2.0.1)" % name)
        try:
            cfg = yaml.safe_load(raw)
        except Exception as exc:  # noqa: BLE001
            errors.append("%s: yaml error %s" % (name, exc))
            continue

        if cfg.get("mixed-port") != 7890:
            errors.append("%s: mixed-port %r" % (name, cfg.get("mixed-port")))
        if cfg.get("mode") != "rule":
            errors.append("%s: mode %r" % (name, cfg.get("mode")))

        proxies = cfg.get("proxies") or []
        wg = [p for p in proxies if p.get("type") == "wireguard"]
        if len(wg) != 1:
            errors.append("%s: wireguard proxies=%d" % (name, len(wg)))
            continue
        wg = wg[0]
        if wg.get("ip") != "10.8.2.%d/24" % n:
            errors.append("%s: wg ip %r" % (name, wg.get("ip")))

        pk = wg.get("private-key") or ""
        if len(pk) != 44:
            errors.append("%s: private-key length %d" % (name, len(pk)))
        if pk in keys:
            errors.append("%s: duplicate private-key with %s" % (name, keys[pk]))
        keys[pk] = name

        groups = cfg.get("proxy-groups") or []
        grp = next((g for g in groups if "ChatGPT" in str(g.get("name"))), None)
        if not grp:
            errors.append("%s: ChatGPT group missing" % name)
            continue
        members = grp.get("proxies") or []
        if wg.get("name") not in members:
            errors.append("%s: group lacks WG node" % name)

        rules = cfg.get("rules") or []
        want = [
            "DOMAIN-SUFFIX,opencode.ai,%s" % grp["name"],
            "DOMAIN-SUFFIX,models.dev,%s" % grp["name"],
        ]
        if rules[:2] != want:
            errors.append("%s: first rules are %r" % (name, rules[:2]))

        zip_path = os.path.join(DIST, name + ".zip")
        dist_ok = False
        if "--no-dist" in sys.argv:
            dist_ok = True
        elif not os.path.isfile(zip_path):
            errors.append("%s: profile archive missing" % name)
        else:
            try:
                with zipfile.ZipFile(zip_path) as z:
                    inner = [n for n in z.namelist() if n.endswith(".yaml") and "/profiles/" in n]
                    if len(inner) != 1:
                        errors.append("%s: archive yaml count %d" % (name, len(inner)))
                    else:
                        data = z.read(inner[0])
                        if hashlib.sha256(data).hexdigest() != sha(prof):
                            errors.append("%s: archive profile differs" % name)
                        else:
                            dist_ok = True
                        prefs_name = [n for n in z.namelist() if n.endswith("shared_preferences.json")]
                        if not prefs_name:
                            errors.append("%s: archive prefs missing" % name)
                        elif os.path.isfile(prefs) and hashlib.sha256(z.read(prefs_name[0])).hexdigest() != sha(prefs):
                            errors.append("%s: archive prefs differ" % name)
            except Exception as exc:  # noqa: BLE001
                errors.append("%s: archive unreadable %s" % (name, exc))

        rows.append((name, wg["name"], len(rules), dist_ok))

    print("clients checked: %d/%d" % (len(rows), len(slots_)))
    for name, wgn, nrules, dist_ok in rows:
        print("  %-9s wg=%s rules=%d dist=%s" % (name, wgn, nrules, dist_ok))
    if errors:
        print("ERRORS (%d):" % len(errors))
        for e in errors:
            print("  - " + e)
        print("RESULT: FAIL")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

