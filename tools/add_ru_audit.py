# -*- coding: utf-8 -*-
# add_ru_audit.py - фиксы по итогам аудита ру-сайтов (17.10, tools/audit_ru_sites.py):
#   Аудит: 35 сайтов / 173 ресурсных хоста. Массового класса «WARP душит» НЕТ
#   (44 не-.ru хоста здоровы). Подтверждены семейства (детерминизм x2 прогонов,
#   DIRECT мгновенный):
#     *.1tv.ru      - через прокси SSL handshake падает x2 (5 с), DIRECT 200 0.5-0.9 с
#                     (включая www.1tv.ru - главная); souz-spaseniya/veterani
#     *.ivi.ru      - corp.ivi.ru: 15851/90097 байт за 18 с x2 (= mysku-симптом),
#                     DIRECT 200 0.78 с
#   УСТРАНЕНО из фиксов: my.drom.ru (CRYPT_E_REVOCATION_OFFLINE идентичен обоим
#   маршрутам = OCSP-проблема сайта), vtb/alfabank (SEC_E_UNTRUSTED_ROOT везде =
#   корень/сертификат). Бот-стены (wb/ozon/avito/citilink/dns/mvideo) curl не
#   проверяет - только браузер, правила не наносим.
# Механика = зеркало add_mysku.py: те же 12 файлов ПРОФИЛЕЙ, вставка после
# category-geoblock-ru, идемпотентно, utf-8, LF. runtime config.yaml не трогаем.
import os, shutil

BASE = r"C:\Temp\!Test opencode"
FILES = [
    r"C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\1791922948349.yaml",
    os.path.join(BASE, "Kiber-amnezia-06.yaml"),
    r"C:\Temp\Amnezia\Kiber-amnezia-05.yaml",
] + [os.path.join(BASE, "kiberkit", "configs", "client%d" % n, "profiles",
                   "1791922948349.yaml") for n in range(3, 12)]

RULES = [
    "DOMAIN-SUFFIX,1tv.ru,DIRECT",
    "DOMAIN-SUFFIX,ivi.ru,DIRECT",
]
ANCHOR = "  - RULE-SET,category-geoblock-ru,DIRECT"
BACKUP = os.path.join(BASE, "settings-backup-1710", "ru-audit-pre-patch")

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
