#!/usr/bin/env python3
"""Dump a stored enrollment profile for local validation. Loopback use only."""

import sqlite3
import sys

DB = "/opt/kiberkit-control/control.db"
rid = sys.argv[1] if len(sys.argv) > 1 else ""
if not rid:
    raise SystemExit("request id required")
conn = sqlite3.connect(DB)
row = conn.execute("SELECT profile FROM requests WHERE id=?", (rid,)).fetchone()
conn.close()
if not row or not row[0]:
    raise SystemExit("profile not found")
sys.stdout.write(row[0])
