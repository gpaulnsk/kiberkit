#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Local E2E check of one Xray client config (no secrets printed)."""
import json
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIENT = ROOT / "client-configs" / "client20.yaml"
XRAY = ROOT / "xray-test" / "xray.exe"
PORT = 10899

text = CLIENT.read_text("utf-8")
uid = re.search(r"uuid: (\S+)", text).group(1)
pbk = re.search(r"public-key: (\S+)", text).group(1)
sid = re.search(r"short-id: (\S+)", text).group(1)

conf = {
    "log": {"loglevel": "warning"},
    "inbounds": [
        {"listen": "127.0.0.1", "port": PORT, "protocol": "socks",
         "settings": {"udp": True}}
    ],
    "outbounds": [
        {
            "protocol": "vless",
            "settings": {"vnext": [{
                "address": "46.226.165.226",
                "port": 8443,
                "users": [{"id": uid, "encryption": "none",
                           "flow": "xtls-rprx-vision"}],
            }]},
            "streamSettings": {
                "network": "tcp",
                "security": "reality",
                "realitySettings": {
                    "serverName": "www.microsoft.com",
                    "fingerprint": "chrome",
                    "publicKey": pbk,
                    "shortId": sid,
                    "spiderX": "",
                },
            },
        },
        {"protocol": "freedom", "tag": "direct"},
    ],
}

tmp = Path(__import__("tempfile").gettempdir()) / "kiber-xray-e2e.json"
tmp.write_text(json.dumps(conf, indent=2), "utf-8")
proc = subprocess.Popen(
    [str(XRAY), "-c", str(tmp)],
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
)
time.sleep(3)
try:
    for url in ("https://api.ipify.org", "https://www.google.com/generate_204"):
        p = subprocess.run(
            ["curl.exe", "-sS", "-m", "25", "--socks5-hostname",
             f"127.0.0.1:{PORT}", "-o", "NUL", "-w", "%{http_code} %{size_download}", url],
            capture_output=True, text=True,
        )
        print(f"{url} -> rc={p.returncode} {p.stdout.strip()}")
    p = subprocess.run(
        ["curl.exe", "-sS", "-m", "25", "--socks5-hostname",
         f"127.0.0.1:{PORT}", "https://api.ipify.org"],
        capture_output=True, text=True,
    )
    print("exit IP:", p.stdout.strip())
finally:
    proc.terminate()
    try:
        out = proc.communicate(timeout=5)[0].decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        proc.kill()
        out = ""
    if out.strip():
        print("xray log tail:", out.strip()[-400:])
