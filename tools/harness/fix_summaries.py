#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""fix_summaries.py - give every plan step a summary that contains an
executable command (gate blocker "trivial summary"), then refresh details.

plan.mjs `add` updates title/summary when the id already exists, so the script
re-adds each step with the extended summary and then calls fill-details to
restore contract-v3 details and hashes.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from apply_plan import PLAN, PLAN_MJS, ROOT, STEPS  # noqa: E402


def run(args: list[str]) -> int:
    cmd = ["node", str(PLAN_MJS)] + args
    print("run: " + " ".join('"%s"' % c if " " in c else c for c in cmd))
    proc = subprocess.run(cmd, shell=False, cwd=str(ROOT), capture_output=True,
                          text=True, encoding="utf-8", errors="replace")
    out = (proc.stdout or "").strip()
    if out:
        print(out)
    if proc.returncode != 0:
        err = (proc.stderr or "").strip()
        if err:
            print(err)
    return proc.returncode


def command_of(step: dict) -> str:
    check = step["detail"]["check"]
    if check.startswith("shell ") or check.startswith("node "):
        return check
    return "shell " + check


def main() -> int:
    for step in STEPS:
        summary = "%s; проверка: %s" % (step["summary"], command_of(step))
        args = ["add", "--id", step["id"], "--title", step["title"], "--summary", summary,
                "--acceptance", step["acceptance"], "--validation", step["validation"],
                "--artifact", step["artifact"]]
        if step["depends_on"]:
            args += ["--depends-on", step["depends_on"]]
        args += ["--needs-detail", "--plan", str(PLAN)]
        rc = run(args)
        if rc != 0:
            print("FAILED at %s" % step["id"])
            return rc

    print("details refresh:")
    rc = subprocess.run([sys.executable, str(ROOT / "fill_details.py")], cwd=str(ROOT)).returncode
    if rc != 0:
        return rc

    return run(["validate", "--plan", str(PLAN)])


if __name__ == "__main__":
    raise SystemExit(main())
