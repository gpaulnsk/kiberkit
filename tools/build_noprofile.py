#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_noprofile.py - degraded profile for kits without a VPS client profile.

Source: any kiberkit/configs/clientN (newest profile).
Output: kiberkit/noprofile/
  profiles/<id>.yaml   same rules, but:
                         - the WireGuard (VPS) proxy is removed (no client key);
                         - the ChatGPT-Швеция group is removed;
                         - every rule that targeted it now targets WARP;
                         - DNS entries no longer pin the removed proxy;
  profiles/providers/  rule-provider cache (no secrets);
  shared_preferences.json  app settings with the degraded profile selected.

The archive published on the site contains this folder, so a download without
a personal profile still starts: WARP works, VPS lists (AI etc.) go via WARP.

Usage:
  python tools\\build_noprofile.py            # build
  python tools\\build_noprofile.py --check    # verify the built folder
"""

from __future__ import annotations

import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONFIGS = ROOT / "kiberkit" / "configs"
OUT = ROOT / "kiberkit" / "noprofile"
VPS_PROXY = "Швеция_Амнезия"
VPS_GROUP = "ChatGPT-Швеция"
LABEL = "КИТ БЕЗ ПРОФИЛЯ (только WARP)"

sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def pick_source() -> tuple[Path, Path] | None:
    """Папка клиента и его единственный yaml (свежий по mtime)."""
    best = None
    for folder in CONFIGS.glob("client*"):
        files = sorted((folder / "profiles").glob("*.yaml")) if folder.is_dir() else []
        if not files:
            continue
        key = files[0].stat().st_mtime
        if best is None or key > best[0]:
            best = (key, folder, files[0])
    return (best[1], best[2]) if best else None


def block_range(lines: list[str], name: str) -> tuple[int, int]:
    start = next(i for i, l in enumerate(lines) if l.strip() == "- name: " + name)
    end = start + 1
    while end < len(lines):
        line = lines[end]
        if line.startswith("- name: "):
            break
        if line and not line[0].isspace() and not line.startswith("-"):
            break
        end += 1
    return start, end


def degrade(text: str) -> tuple[str, int]:
    lines = text.splitlines()
    for name in (VPS_GROUP, VPS_PROXY):
        start, end = block_range(lines, name)
        del lines[start:end]
    out = []
    for line in lines:
        line = line.replace("#" + VPS_PROXY, "")
        line = line.replace(VPS_GROUP, "WARP")
        out.append(line)
    return "\n".join(out) + "\n", len(out)


def build_prefs(src_prefs: Path, profile_id: str) -> dict:
    data = json.loads(src_prefs.read_text(encoding="utf-8"))
    cfg = json.loads(data["flutter.config"])
    profiles = cfg.get("profiles") or []
    if not profiles:
        raise SystemExit("в shared_preferences.json нет profiles")
    profiles[0]["id"] = profile_id
    profiles[0]["label"] = LABEL
    profiles[0]["selectedMap"] = {"GLOBAL": "WARP"}
    profiles[0]["unfoldSet"] = ["WARP", "GLOBAL"]
    cfg["currentProfileId"] = profile_id
    data["flutter.config"] = json.dumps(cfg, ensure_ascii=False, separators=(",", ":"))
    return data


def build() -> int:
    src = pick_source()
    if not src:
        print("нет kiberkit\\configs\\clientN\\profiles\\*.yaml - не из чего собрать")
        return 1
    folder, yaml = src
    text = yaml.read_text(encoding="utf-8")
    wg = re.search(r"^\s*private-key:\s*(\S+)\s*$", text.split("proxy-groups:")[0], re.M)
    private = wg.group(1) if wg else None
    if not private:
        print("в источнике нет wireguard private-key - это не профиль кита?")
        return 1

    degraded, lines = degrade(text)
    if VPS_PROXY in degraded or VPS_GROUP in degraded:
        print("! остались ссылки на VPS-узел/группу")
        return 1
    if private in degraded:
        print("! приватный ключ клиента попал в деградированный профиль")
        return 1

    profile_id = yaml.stem
    if OUT.is_dir():
        shutil.rmtree(OUT)
    (OUT / "profiles").mkdir(parents=True)
    (OUT / "profiles" / yaml.name).write_text(degraded, encoding="utf-8", newline="\n")
    providers = folder / "profiles" / "providers"
    if providers.is_dir():
        shutil.copytree(providers, OUT / "profiles" / "providers")
    prefs = build_prefs(folder / "shared_preferences.json", profile_id)
    (OUT / "shared_preferences.json").write_text(
        json.dumps(prefs, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8", newline="\n")

    proxies = len(re.findall(r"^- name: ", degraded.split("proxy-groups:")[0], re.M))
    print("источник: %s" % folder.name)
    print("профиль:  %s (%d строк, прокси %d, из них VPS нет)" % (yaml.name, lines, proxies - 1))
    print("записано: %s" % OUT)
    return check()


def check() -> int:
    yamls = list((OUT / "profiles").glob("*.yaml"))
    prefs = OUT / "shared_preferences.json"
    if len(yamls) != 1 or not prefs.is_file():
        print("check: FAIL - нет %s/profiles/*.yaml или shared_preferences.json" % OUT)
        return 1
    text = yamls[0].read_text(encoding="utf-8")
    problems = []
    if VPS_PROXY in text:
        problems.append("остался прокси VPS")
    if VPS_GROUP in text:
        problems.append("осталась группа VPS")
    if "type: wireguard" in text:
        problems.append("остался wireguard-прокси")
    if "server: 46.226.165.226" in text:
        problems.append("остался адрес VPS")
    rules = len(re.findall(r"^\s*- (DOMAIN|RULE-SET|AND|MATCH)", text, re.M))
    if rules < 300:
        problems.append("мало правил: %d" % rules)
    if "WARP" not in text:
        problems.append("нет группы WARP")
    if problems:
        print("check: FAIL - " + "; ".join(problems))
        return 1
    print("check: OK - 1 профиль, %d правил, WARP, VPS удалён" % rules)
    return 0


def main(argv: list[str]) -> int:
    if "--check" in argv:
        return check()
    return build()


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
