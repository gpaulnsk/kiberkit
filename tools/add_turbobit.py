# -*- coding: utf-8 -*-
# add_turbobit.py - add DOMAIN-SUFFIX,turbobit.net,ChatGPT-Shvetsiya rule
# Inserted right after the tavily line (both go -> VPS) in every profile copy
# and in the runtime config. UTF-8 in/out, CRLF preserved.
#
# WHY: turbobit.net is on the RKN registry block list -> DIRECT is dead
# (DPI kills the connection after SNI). WARP exit IPs are banned by turbobit
# for free downloads (ipBan: "Dostup s etogo IP..."). The VPS IP passes the
# whole free-download flow (ipBan=null, downloadUrl received).
import re, io

RULE = u"  - DOMAIN-SUFFIX,turbobit.net,ChatGPT-\u0428\u0432\u0435\u0446\u0438\u044f"
ANCHOR = re.compile(r"^(\s*)-\s*DOMAIN-SUFFIX,tavily\.com,", re.M)

FILES = [
    r"C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\1791922948349.yaml",
    r"C:\Users\Paul2\AppData\Roaming\KiberportalX\config.yaml",
    r"C:\Temp\!Test opencode\Kiber-amnezia-06.yaml",
    r"C:\Temp\Amnezia\Kiber-amnezia-05.yaml",
] + [r"C:\Temp\!Test opencode\kiberkit\configs\client%d\profiles\1791922948349.yaml" % n
     for n in range(3, 12)]

for path in FILES:
    try:
        with io.open(path, "r", encoding="utf-8", newline="") as f:
            text = f.read()
    except IOError as e:
        print("SKIP (not found): %s" % path)
        continue

    if "turbobit.net" in text:
        print("ALREADY: %s" % path)
        continue

    m = ANCHOR.search(text)
    if not m:
        print("NO ANCHOR: %s" % path)
        continue

    # find end of the anchor line to keep its newline style
    eol = "\r\n" if text[m.start():text.find("\n", m.start())].endswith("\r") else "\n"
    line_end = text.find("\n", m.start())
    new_rule = m.group(1) + u"- DOMAIN-SUFFIX,turbobit.net,ChatGPT-\u0428\u0432\u0435\u0446\u0438\u044f" + eol
    text = text[:line_end + 1] + new_rule + text[line_end + 1:]

    with io.open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    print("PATCHED: %s" % path)
