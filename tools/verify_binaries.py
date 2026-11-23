#!/usr/bin/env python3
"""verify_binaries.py - check the patched kit binaries.

The core hash must appear twice in the helper (embedded TOKEN) and once in
data/app.so (CORE_SHA256). Exits 0 on PASS, 1 otherwise.
"""

import hashlib
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent / "kiberkit" / "KiberportalX"
CORE = ROOT / "KiberportalXCore.exe"
HELPER = ROOT / "KiberportalXHelperService.exe"
APPSO = ROOT / "data" / "app.so"

missing = [str(p) for p in (CORE, HELPER, APPSO) if not p.is_file()]
if missing:
    print("missing:", ", ".join(missing))
    raise SystemExit(1)

core_hash = hashlib.sha256(CORE.read_bytes()).hexdigest().encode()
helper_count = HELPER.read_bytes().count(core_hash)
appso_count = APPSO.read_bytes().count(core_hash)

print("core sha256:", core_hash.decode())
print("helper token count:", helper_count, "(expect 2)")
print("app.so CORE_SHA256 count:", appso_count, "(expect 1)")
print("RESULT:", "PASS" if helper_count == 2 and appso_count == 1 else "FAIL")
raise SystemExit(0 if helper_count == 2 and appso_count == 1 else 1)
