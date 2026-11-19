#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""usd_kit_launch.py - start USDownloader through the kiberkit proxy.

USDownloader is a native Delphi app: HTTPS_PROXY is ignored, but it has its own
HTTP proxy settings. This launcher:
  1. refuses to run while USDownloader is open;
  2. backs up USDownloader.ini;
  3. sets [Proxy] UseHTTPProxy=1, [HTTPProxy] 127.0.0.1:7890 (mihomo mixed port);
  4. starts USDownloader and waits for it to exit;
  5. restores the original ini.

The kit routes fil.su DIRECT, so the downloader exits from the home IP exactly
like a VPN-off run. To use the Swedish VPS instead, change the fil.su rule.

Usage:
  python tools\\usd_kit_launch.py            # launch
  python tools\\usd_kit_launch.py --check    # show current proxy settings
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from datetime import datetime

EXE = r"C:\Temp\USDownloader\USDownloader.exe"
INI = r"C:\Temp\USDownloader\USDownloader.ini"
PORT = 7890
LOG = r"C:\Temp\USDownloader\usd-kit.log"

SETTINGS = {
    ("Proxy", "UseHTTPProxy"): "1",
    ("Proxy", "UseHTTPSocks"): "0",
    ("HTTPProxy", "Address"): "127.0.0.1",
    ("HTTPProxy", "Port"): str(PORT),
    ("HTTPProxy", "Login"): "",
    ("HTTPProxy", "Password"): "",
}


def log(msg: str) -> None:
    line = "%s %s" % (datetime.now().strftime("%Y-%m-%d %H:%M:%S"), msg)
    print(line)
    try:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except Exception:
        pass


def read_ini() -> str:
    with open(INI, "r", encoding="cp1251", newline="") as fh:
        return fh.read()


def write_ini(text: str) -> None:
    with open(INI, "w", encoding="cp1251", newline="") as fh:
        fh.write(text)


def set_values(text: str, values: dict) -> str:
    lines = text.split("\r\n")
    section = ""
    seen = set()
    out = []
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1]
        if "=" in line and not stripped.startswith(";"):
            key = line.split("=", 1)[0].strip()
            pair = (section, key)
            if pair in values:
                line = "%s=%s" % (key, values[pair])
                seen.add(pair)
        out.append(line)
    for (sec, key), val in values.items():
        if (sec, key) in seen:
            continue
        # append to an existing section
        start = None
        for i, line in enumerate(out):
            if line.strip() == "[%s]" % sec:
                start = i
                break
        if start is None:
            out += ["", "[%s]" % sec, "%s=%s" % (key, val)]
        else:
            insert = start + 1
            while insert < len(out) and not out[insert].strip().startswith("["):
                insert += 1
            out.insert(insert, "%s=%s" % (key, val))
    return "\r\n".join(out)


def show() -> int:
    text = read_ini()
    section = ""
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1]
        if section in ("Proxy", "HTTPProxy", "HTTPSocks") and "=" in line:
            print("%-12s %s" % (section, line.strip()))
    return 0


def main(argv: list[str]) -> int:
    if "--check" in argv:
        return show()
    if not os.path.isfile(EXE):
        log("ERROR: %s not found" % EXE)
        return 1
    running = subprocess.run(["tasklist", "/FI", "IMAGENAME eq USDownloader.exe"],
                             capture_output=True, text=True)
    if "USDownloader.exe" in (running.stdout or ""):
        log("USDownloader is already running - close it first, then run this shortcut")
        return 1

    original = read_ini()
    backup = INI + ".bak-" + datetime.now().strftime("%Y%m%d-%H%M%S")
    shutil.copy2(INI, backup)
    write_ini(set_values(original, SETTINGS))
    log("proxy set: 127.0.0.1:%d (backup %s)" % (PORT, os.path.basename(backup)))

    try:
        proc = subprocess.Popen([EXE], cwd=os.path.dirname(EXE))
        log("USDownloader started, pid %d; settings will be restored on exit" % proc.pid)
        proc.wait()
    finally:
        write_ini(original)
        log("USDownloader closed; ini restored")
        try:
            os.remove(backup)
        except OSError:
            pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
