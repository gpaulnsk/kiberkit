# -*- coding: utf-8 -*-
# add_aliexpress.py - split AliExpress routing across channels (17.10):
#   aliexpress.ru  -> DIRECT                (корзина/покупки живут только с домашнего РФ-IP;
#                                            дифференциал подтверждён: прокси OFF = корзина грузится)
#   alicdn.com     -> DIRECT                (общая статика обеих площадок, быстрее с домашнего IP;
#                                            CDN проверен: отвечает обоим маршрутам)
#   aliexpress.com -> ChatGPT-Швеция (VPS)  (с IP VPS международный .com отдаётся чисто: 507 КБ,
#                                            punish=0; с РФ-IP гейт кидает на .ru)
# Механика = зеркало patch_profile_ai.py: те же 12 файлов ПРОФИЛЕЙ (runtime config.yaml —
# generated view, не трогаем), вставка в секцию rules, идемпотентно, utf-8, LF.
import os, shutil

BASE = r"C:\Temp\!Test opencode"
FILES = [
    r"C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\1791922948349.yaml",
    os.path.join(BASE, "Kiber-amnezia-06.yaml"),
    r"C:\Temp\Amnezia\Kiber-amnezia-05.yaml",
] + [os.path.join(BASE, "kiberkit", "configs", "client%d" % n, "profiles",
                   "1791922948349.yaml") for n in range(3, 12)]

RULES = [
    "DOMAIN-SUFFIX,aliexpress.ru,DIRECT",
    "DOMAIN-SUFFIX,alicdn.com,DIRECT",
    "DOMAIN-SUFFIX,aliexpress.com,ChatGPT-Швеция",
]
ANCHOR = "  - RULE-SET,category-geoblock-ru,DIRECT"
BACKUP = os.path.join(BASE, "settings-backup-1610", "aliexpress-pre-patch")

changed = 0
for i, f in enumerate(FILES):
    if not os.path.exists(f):
        print("MISSING:", f)
        continue
    lines = open(f, encoding="utf-8-sig").read().splitlines()
    ri = next((j for j, l in enumerate(lines) if l.rstrip() == "rules:"), None)
    if ri is None:
        print("NO rules: in", f)
        continue
    existing = set(l.strip().lstrip("- ").strip() for l in lines[ri:])
    to_add = [r for r in RULES if r not in existing]
    if not to_add:
        print("already ok:", f)
        continue
    # бэкап оригинала (как в tavily-pre-patch)
    if not os.path.isdir(BACKUP):
        os.makedirs(BACKUP)
    dst = os.path.join(BACKUP, "%02d_%s" % (i, os.path.basename(f)))
    shutil.copy2(f, dst)
    ai = next((j for j, l in enumerate(lines) if l.rstrip() == ANCHOR), None)
    mi = next((j for j, l in enumerate(lines) if l.rstrip().endswith("MATCH,WARP")), None)
    if ai is not None:
        ins = ai + 1
    elif mi is not None:
        ins = mi
    else:
        ins = ri + 1
    lines[ins:ins] = ["  - " + r for r in to_add]
    open(f, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    changed += 1
    print("patched (+%d, inserted before line %d) backup=%s: %s" %
          (len(to_add), ins + 1, os.path.basename(dst), f))
print("changed %d files" % changed)
