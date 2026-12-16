#!/usr/bin/env python3
"""Merge custom explicit rules from the old profile template into the new one."""
import sys


def load(path):
    with open(path, "r", encoding="utf-8", newline="") as f:
        return f.read()


old_path, new_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
old = load(old_path)
new = load(new_path)

def rules_section(lines):
    start = None
    for i, line in enumerate(lines):
        if line.strip() == "rules:":
            start = i + 1
            break
    if start is None:
        return []
    out = []
    for line in lines[start:]:
        if line and not line[0].isspace():
            break
        if line.strip().startswith("- "):
            out.append(line)
    return out


new_lines = new.splitlines()
newline = "\r\n" if "\r\n" in new else "\n"
existing = set(line.strip() for line in new_lines)
missing = []
for line in rules_section(old.splitlines()):
    s = line.strip()
    rule = s[2:].strip()
    if rule.startswith(("RULE-SET,", "MATCH,", "AND,", "OR,", "NOT,")):
        continue
    if s not in existing:
        missing.append(line)
        existing.add(s)

if missing:
    anchor = None
    for i, line in enumerate(new_lines):
        if line.strip().startswith("- ") and "DOMAIN-SUFFIX,models.dev," in line:
            anchor = i
            break
    if anchor is None:
        for i, line in enumerate(new_lines):
            if line.strip() == "rules:":
                anchor = i
                break
    if anchor is None:
        raise SystemExit("rules anchor not found")
    for offset, line in enumerate(missing, 1):
        new_lines.insert(anchor + offset, line)
    new = newline.join(new_lines) + newline

with open(out_path, "w", encoding="utf-8", newline="") as f:
    f.write(new)
print("merged_rules=%d" % len(missing))
