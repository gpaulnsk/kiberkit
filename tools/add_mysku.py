# -*- coding: utf-8 -*-
# add_mysku.py - mysku.club/ru -> DIRECT (17.10):
#   Жалоба: https://mysku.club/blog/russia-stores/109046.html не открывается (виснет).
#   Диагностика: в профиле для mysku нет правила -> MATCH,WARP; через прокси ядра
#   страница виснет (16 КБ за 20 с, таймаут). Сайт на RU-хостинге selectel
#   (77.246.157.212): с РФ-IP напрямую 200 за 1.5 с, с VPS (ФИ) 200 за 0.9 с —
#   работают ОБА чистых маршрута, WARP-нода единственный узкий горлышко.
#   mysku.ru -> 301 -> mysku.club (один сайт, суффиксы оба).
#   Волна 2 (после проверки браузером): текст открылся, но иллюстрации еле грузились —
#   картинки постов лежат на СОБСТВЕННЫХ CDN сайта (art/pnt/ext.mysku-st.net,
#   img/pic.mysku-st.ru, 77 упоминаний URL в посте), правила клуб/ру их не покрывают
#   -> MATCH,WARP (мелкие файлы шли по 0.6-1.1 с вместо 0.4-0.6 DIRECT, при
#   параллельной загрузке в браузере — «с трудом»). Оба суффикса CDN -> DIRECT.
#   Решение: mysku.club/ru + mysku-st.net/ru DIRECT (RU-сайт, быстрее с домашнего IP).
# Механика = зеркало add_aliexpress.py: те же 12 файлов ПРОФИЛЕЙ (runtime config.yaml —
# generated view, не трогаем), вставка после category-geoblock-ru, идемпотентно, utf-8, LF.
import os, shutil

BASE = r"C:\Temp\!Test opencode"
FILES = [
    r"C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\1791922948349.yaml",
    os.path.join(BASE, "Kiber-amnezia-06.yaml"),
    r"C:\Temp\Amnezia\Kiber-amnezia-05.yaml",
] + [os.path.join(BASE, "kiberkit", "configs", "client%d" % n, "profiles",
                   "1791922948349.yaml") for n in range(3, 12)]

RULES = [
    "DOMAIN-SUFFIX,mysku.club,DIRECT",
    "DOMAIN-SUFFIX,mysku.ru,DIRECT",
    "DOMAIN-SUFFIX,mysku-st.net,DIRECT",
    "DOMAIN-SUFFIX,mysku-st.ru,DIRECT",
]
ANCHOR = "  - RULE-SET,category-geoblock-ru,DIRECT"
BACKUP = os.path.join(BASE, "settings-backup-1710", "mysku-pre-patch")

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
