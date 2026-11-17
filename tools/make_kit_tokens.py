#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""make_kit_tokens.py - per-client tokens for the report API.

- keeps existing tokens from the local cache artifacts/kit-tokens.json;
- generates new ones for every kiberkit/configs/clientN;
- writes token.txt into each client config folder (it ships inside clientN.zip);
- prints the JSON to upload to the VPS as /opt/kit-tokens.json.

Usage: python tools/make_kit_tokens.py [--upload]
"""

from __future__ import annotations

import json
import secrets
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / "artifacts" / "kit-tokens.json"
CONFIGS = ROOT / "kiberkit" / "configs"


def main() -> int:
    existing: dict[str, str] = {}
    if CACHE.is_file():
        try:
            existing = json.loads(CACHE.read_text(encoding="utf-8"))
        except Exception:
            existing = {}

    tokens: dict[str, str] = {}
    for folder in sorted(p for p in CONFIGS.glob("client*") if p.is_dir()):
        name = folder.name
        token = existing.get(name) or secrets.token_urlsafe(24)
        tokens[name] = token
        (folder / "token.txt").write_text(token + "\n", encoding="utf-8", newline="\n")

    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text(json.dumps(tokens, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print("clients:", len(tokens), "| cache:", CACHE)
    print("preview:", list(tokens.items())[:2])

    if "--upload" in sys.argv:
        subprocess.run(["scp", "-q", str(CACHE), "root@46.226.165.226:/opt/kit-tokens.json"], check=False)
        print("uploaded to /opt/kit-tokens.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
