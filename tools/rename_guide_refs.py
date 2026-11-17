#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""rename_guide_refs.py - rename FIELD-GUIDE-RU.md to CLIENT-GUIDE-RU.md
and update every reference, reading/writing files strictly as UTF-8.
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

OLD = ROOT / "docs" / "FIELD-GUIDE-RU.md"
NEW = ROOT / "docs" / "CLIENT-GUIDE-RU.md"
if OLD.exists() and not NEW.exists():
    OLD.rename(NEW)
    print("renamed:", OLD.name, "->", NEW.name)

TARGETS = [
    ROOT / "AGENTS.md",
    ROOT / "CLIENT-UPDATE.md",
    NEW,
    ROOT / "docs" / "FIELD-CYCLE.md",
    ROOT / "docs" / "ROADMAP.md",
    ROOT / "tools" / "field" / "make_field_kit.ps1",
    ROOT / "tools" / "field" / "make_remote_pack.ps1",
    ROOT / "tools" / "publish_release.ps1",
]

for path in TARGETS:
    if not path.is_file():
        continue
    text = path.read_text(encoding="utf-8")
    new = text.replace("FIELD-GUIDE-RU.md", "CLIENT-GUIDE-RU.md").replace("FIELD-GUIDE.md", "CLIENT-GUIDE.md")
    if new != text:
        path.write_text(new, encoding="utf-8", newline="")
        print("updated:", path.relative_to(ROOT))

# sanity: no mojibake markers left
bad = []
for path in TARGETS:
    if path.is_file() and ("Рџ" in path.read_text(encoding="utf-8", errors="replace")):
        bad.append(str(path))
print("mojibake files:", bad or "none")
