# -*- coding: utf-8 -*-
# audit_ru_sites.py v2 - разовый аудит «проблемных зон загрузки» (17.10):
#   Класс проблемы mysku: сам сайт открывается, а его ресурсные домены (CDN,
#   картинки, CSS/JS, шрифты) не покрыты прямыми правилами и уходят в MATCH,WARP.
#   Аудит ТОЛЬКО читает, рестарт не нужен.
#   v1 показал пробелы метода: (а) SPA отдают картинки БЕЗ расширения в URL —
#   нужен сбор всех абсолютных хостов; (б) w3.org — неймспейс, не ресурс;
#   (в) рекламные трекеры/счётчики не влияют на контент — исключены;
#   (г) контентные CDN режут hotlink без Referer — даём Referer;
#   (д) бот-стены (401/429/439) не о маршрутной проблеме — в отчёт отдельно.
# Вывод: отчёт UTF-8 tools/audit/ru_sites_audit_1710.txt (+ сводка в консоль).
import re, ssl, time, os, urllib.request, urllib.error
from urllib.parse import urljoin, urlparse
from concurrent.futures import ThreadPoolExecutor

PROXY = "http://127.0.0.1:7890"
TIMEOUT = 14
UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
CTX = ssl.create_default_context()

SITES = [
    ("Медиа", "https://lenta.ru/"),
    ("Медиа", "https://ria.ru/"),
    ("Медиа", "https://www.kommersant.ru/"),
    ("Медиа", "https://www.rbc.ru/"),
    ("Медиа", "https://www.gazeta.ru/"),
    ("Медиа", "https://www.interfax.ru/"),
    ("Медиа", "https://www.1tv.ru/"),
    ("Медиа", "https://www.championat.com/"),
    ("Маркетплейсы", "https://www.wildberries.ru/"),
    ("Маркетплейсы", "https://www.ozon.ru/"),
    ("Маркетплейсы", "https://www.citilink.ru/"),
    ("Маркетплейсы", "https://www.mvideo.ru/"),
    ("Маркетплейсы", "https://www.dns-shop.ru/"),
    ("Объявления", "https://www.avito.ru/"),
    ("Недвижимость", "https://www.cian.ru/"),
    ("Авто", "https://www.drom.ru/"),
    ("Банки", "https://www.tinkoff.ru/"),
    ("Банки", "https://www.sber.ru/"),
    ("Банки", "https://www.vtb.ru/"),
    ("Банки", "https://www.alfabank.ru/"),
    ("Банки", "https://www.banki.ru/"),
    ("Гос", "https://www.gosuslugi.ru/"),
    ("Гос", "https://www.mos.ru/"),
    ("Гос", "https://www.nalog.gov.ru/"),
    ("Гос", "https://www.pochta.ru/"),
    ("Соцсети", "https://vk.com/"),
    ("Соцсети", "https://ok.ru/"),
    ("Техно/сервисы", "https://ya.ru/"),
    ("Техно/сервисы", "https://dzen.ru/"),
    ("Техно/сервисы", "https://mail.ru/"),
    ("Техно/сервисы", "https://habr.com/ru/"),
    ("Техно/сервисы", "https://2gis.ru/"),
    ("Кино/стриминг", "https://www.kinopoisk.ru/"),
    ("Кино/стриминг", "https://www.ivi.ru/"),
    ("Еда", "https://samokat.ru/"),
]

# расширения контентных ресурсов (для приоритета и относительных путей)
EXTS = ("css", "js", "png", "jpg", "jpeg", "gif", "webp", "svg", "avif",
        "ico", "woff", "woff2", "ttf", "otf", "eot", "mp4", "webm")
# трекеры/счётчики/SDK: не влияют на контент страницы
TRACKERS = ("doubleclick", "googletagmanager", "google-analytics", "adnxs",
            "criteo", "top.mail.ru", "hotlog", "counter.yadro.ru",
            "mc.yandex.ru", "clarity.ms", "sentry.io", "w3.org",
            "facebook.net", "skcrtxr", "relap.io", "top-fwz1",
            "top100.ru", "tns-counter", "webvisor", "sputnik.ru/stats",
            "servicepipe", "adfox", "tidio", "zendesk")
BLOCKED_HTTP = (401, 403, 404, 429, 439, 451, 498, 503)

RX_ABS = re.compile(r"""(?:(?:https?:)?//)[^'"<>\s\)\]]+""", re.I)
RX_REL = re.compile(r"""["'](/[^'"<>\s\)\]]+\.(?:%s)(?:\?[^'"<>\s\)\]]*)?)["']""" % "|".join(EXTS), re.I)


def fetch(url, via_proxy, referer=None, timeout=TIMEOUT):
    handlers = []
    if via_proxy:
        handlers.append(urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}))
    else:
        handlers.append(urllib.request.ProxyHandler({}))
    handlers.append(urllib.request.HTTPSHandler(context=CTX))
    opener = urllib.request.build_opener(*handlers)
    hdrs = {"User-Agent": UA, "Accept": "*/*",
            "Accept-Language": "ru-RU,ru;q=0.9,en;q=0.8"}
    if referer:
        hdrs["Referer"] = referer
    req = urllib.request.Request(url, headers=hdrs)
    t0 = time.time()
    try:
        r = opener.open(req, timeout=timeout)
        data = r.read(400000)
        return r.status, time.time() - t0, len(data), data, None
    except urllib.error.HTTPError as e:
        return e.code, time.time() - t0, 0, b"", None
    except Exception as e:
        return 0, time.time() - t0, 0, b"", (type(e).__name__ + ":" + str(e))[:110]


def resource_hosts(page_url, html):
    """host -> (sample_url, count, has_content_ext): все абсолютные ссылки,
    приоритет - URL с контентным расширением; относительные пути тоже."""
    hosts = {}

    def add(u):
        try:
            host = urlparse(u).netloc.lower().split("@")[-1].split(":")[0]
        except Exception:
            return
        if not host or any(t in host for t in TRACKERS):
            return
        path = urlparse(u).path.lower()
        has_ext = path.endswith(EXTS)
        if host not in hosts:
            hosts[host] = [u, 0, has_ext]
        hosts[host][1] += 1
        if has_ext and not hosts[host][2]:
            hosts[host][0] = u
            hosts[host][2] = True

    text = html.decode("utf-8", "ignore")
    for c in set(RX_ABS.findall(text)):
        if c.startswith("//"):
            add("https:" + c)
        else:
            add(c)
    for c in set(RX_REL.findall(text)):
        add(urljoin(page_url, c))
    page_host = urlparse(page_url).netloc.lower().replace("www.", "", 1)
    out = {}
    for h, (u, cnt, hx) in hosts.items():
        hh = h.replace("www.", "", 1)
        if hh == page_host and not hx:
            continue  # сам сайт уже проверен главной; субдомены тестируем
        if not hx and cnt < 2:
            continue  # одиночная внешняя ссылка-страница = не контент
        out[h] = u
    return out


def reg(host):
    p = host.split(".")
    return ".".join(p[-2:]) if len(p) >= 2 else host


def main():
    t_start = time.time()
    lines = []
    per_site = {}
    not_checked = []

    print("phase 1: %d homepages via proxy" % len(SITES))
    with ThreadPoolExecutor(max_workers=8) as ex:
        res = list(ex.map(lambda s: (s, fetch(s[1], True, None, 18)), SITES))
    for (cat, url), (st, t, n, data, err) in res:
        host = urlparse(url).netloc.replace("www.", "")
        rec = {"cat": cat, "url": url,
               "main": "%s %.1fs %s" % (st, t, err or ("%dKB" % (n // 1024)))}
        if st == 200:
            rec["hosts"] = resource_hosts(url, data)
        else:
            rec["hosts"] = {}
            not_checked.append((host, st))
        per_site[host] = rec

    tasks = []
    for sh, rec in per_site.items():
        for h, u in sorted(rec["hosts"].items())[:30]:
            tasks.append((sh, h, u))
    print("phase 2: %d host samples via proxy" % len(tasks))
    with ThreadPoolExecutor(max_workers=12) as ex:
        got = list(ex.map(
            lambda tk: (tk, fetch(tk[2], True, per_site[tk[0]]["url"])), tasks))
    for (tk, (st, t, n, data, err)) in got:
        sh, h, u = tk
        bad = (st == 0 or st in BLOCKED_HTTP or t >= 3.0)
        per_site[sh].setdefault("res", {})[h] = {
            "st": st, "t": round(t, 2), "u": u, "bad": bad, "err": err}

    # подозрительные -> повтор DIRECT
    flagged = [(sh, h) for sh in per_site for h, r in per_site[sh].get("res", {}).items()
               if r["bad"]]
    print("phase 3: %d flagged -> DIRECT recheck" % len(flagged))
    with ThreadPoolExecutor(max_workers=10) as ex:
        got = list(ex.map(
            lambda fk: (fk, fetch(per_site[fk[0]]["res"][fk[1]]["u"], False,
                                  per_site[fk[0]]["url"], 16)), flagged))
    for (fk, (st, t, n, data, err)) in got:
        per_site[fk[0]]["res"][fk[1]]["dir"] = {"st": st, "t": round(t, 2), "err": err}

    fix_direct, dead, slow_all, foreign = [], [], [], []
    for sh in sorted(per_site):
        rec = per_site[sh]
        lines.append("## %s [%s]  main: %s" % (sh, rec["cat"], rec["main"]))
        for h, r in sorted(rec.get("res", {}).items()):
            tag = "ok "
            if r["bad"]:
                tag = "SLOW" if r["st"] else "ERR "
            line = "   [%s] %-38s proxy=%s %ss" % (tag, h, r["st"], r["t"])
            if r.get("err"):
                line += " (%s)" % r["err"]
            if "dir" in r:
                d = r["dir"]
                line += "   DIRECT=%s %ss" % (d["st"], d["t"])
                if d["err"]:
                    line += " (%s)" % d["err"]
            lines.append(line)
            if r["bad"] and "dir" in r:
                d = r["dir"]
                entry = (h, sh, r, d)
                if r["st"] not in (0,) and r["st"] in BLOCKED_HTTP and d["st"] == r["st"]:
                    dead.append(entry)          # одинаковый отказ на обоих = не маршрут
                elif d["st"] == 200 and d["t"] <= 3.0:
                    fix_direct.append(entry)    # WARP медленный, DIRECT быстрый
                elif d["st"] == 0 or d["st"] in BLOCKED_HTTP:
                    dead.append(entry)
                else:
                    slow_all.append(entry)
            if not r["bad"] and (not h.endswith(".ru") and ".ru." not in h
                                 and not h.endswith((".su", ".net.ru", ".com.ru"))):
                foreign.append((h, sh, r))
        lines.append("")

    lines.append("=" * 70)
    lines.append("ИТОГ-1: класс «ресурс висит на WARP, DIRECT быстрый» — правки-кандидаты:")
    agg = {}
    for h, sh, r, d in fix_direct:
        agg.setdefault(reg(h), {"hosts": set(), "sites": set()})
        agg[reg(h)]["hosts"].add(h)
        agg[reg(h)]["sites"].add(sh)
    if not agg:
        lines.append("  (не найдено)")
    for suf in sorted(agg):
        g = agg[suf]
        lines.append("  DOMAIN-SUFFIX,%s,DIRECT      (хосты: %s; сайты: %s)" % (
            suf, ", ".join(sorted(g["hosts"])), ", ".join(sorted(g["sites"]))))
    lines.append("ИТОГ-2: непроверено из-за бот-стены (только браузер): %s" %
                 ", ".join("%s=%s" % x for x in not_checked))
    if dead:
        lines.append("ИТОГ-3: отказ на ОБОИХ маршрутах (не класс WARP):")
        for h, sh, r, d in dead:
            lines.append("  %s (сайт %s): proxy=%s/DIRECT=%s" % (h, sh, r["st"], d["st"]))
    if slow_all:
        lines.append("ИТОГ-4: медленно везде:")
        for h, sh, r, d in slow_all:
            lines.append("  %s (сайт %s): proxy=%s %ss / DIRECT=%s %ss" % (
                h, sh, r["st"], r["t"], d["st"], d["t"]))
    lines.append("ИТОГ-5: не-.ru хосты с контентом (проверены, %s шт.):" % len(foreign))
    for h, sh, r in sorted(foreign, key=lambda x: (x[1], x[0])):
        lines.append("  %-36s %s: proxy=%s %ss" % (h, sh, r["st"], r["t"]))

    report = "\n".join(lines) + "\n"
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                       "audit", "ru_sites_audit_1710.txt")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    open(out, "w", encoding="utf-8").write(report)
    print("DONE %.0fs; sites=%d; host-tests=%d; flagged=%d; report=%s" % (
        time.time() - t_start, len(per_site), len(tasks), len(flagged), out))


if __name__ == "__main__":
    main()
