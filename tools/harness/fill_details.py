#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""fill_details.py - upsert details for s1..s6 through plan.mjs fill-details.

Takes the detail texts from apply_plan.py (single source of truth), writes a
contract-v3 spec JSON and lets plan.mjs render details/sN.md and refresh
detail_sha256 itself, so hashes always match.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from apply_plan import PLAN, PLAN_MJS, ROOT, STEPS  # noqa: E402


def main() -> int:
    spec = {
        "steps": [
            {
                "id": step["id"],
                "details": {
                    "what_now": step["detail"]["now"],
                    "what_to_do": step["detail"]["todo"],
                    "check": step["detail"]["check"],
                    "risks": step["detail"]["risks"],
                },
            }
            for step in STEPS
        ]
    }
    spec_path = ROOT / "artifacts" / "details-spec.json"
    spec_path.parent.mkdir(parents=True, exist_ok=True)
    spec_path.write_text(json.dumps(spec, ensure_ascii=False, indent=2), encoding="utf-8")
    print("spec: %s" % spec_path)

    cmd = ["node", str(PLAN_MJS), "fill-details", "--spec", str(spec_path), "--plan", str(PLAN)]
    print("run: " + " ".join('"%s"' % c if " " in c else c for c in cmd))
    proc = subprocess.run(cmd, shell=False, cwd=str(ROOT), capture_output=True,
                          text=True, encoding="utf-8", errors="replace")
    print((proc.stdout or "").strip())
    if proc.returncode != 0:
        print((proc.stderr or "").strip())
        return proc.returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
