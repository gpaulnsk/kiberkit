#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""make_kiberkit_site.py - build the Kiberkit landing page (kiberkit.duckdns.org).

Input:  updates/latest.json (written by tools/write-update-manifests.ps1)
Output: artifacts/site/index.html (UTF-8, no BOM)
"""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "updates" / "latest.json"
OUT = ROOT / "artifacts" / "site" / "index.html"

HTML = """<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="icon" type="image/png" href="/logo-64.png">
<title>Киберкит — скачать</title>
<style>
:root {{ color-scheme: dark; --bg:#0d1017; --panel:#151b26; --line:#243044;
         --text:#e9edf5; --muted:#96a0b5; --accent:#45c2a8; --accent2:#2f7cf6; }}
* {{ box-sizing:border-box; }}
body {{ margin:0; background:radial-gradient(900px 500px at 20% -10%, #17354a 0%, var(--bg) 55%);
        color:var(--text); font-family:"Segoe UI",-apple-system,Roboto,sans-serif; }}
.wrap {{ max-width:880px; margin:0 auto; padding:48px 20px 64px; }}
.head {{ display:flex; align-items:center; gap:18px; margin-bottom:10px; }}
.logo {{ width:76px; height:76px; border-radius:20px; box-shadow:0 8px 30px #0008; }}
h1 {{ font-size:34px; margin:0; letter-spacing:-.5px; }}
.badge {{ display:inline-block; margin-left:10px; padding:4px 10px; border-radius:999px;
          background:#173f38; color:#7fe3cc; font-size:13px; vertical-align:middle; }}
.lead {{ color:var(--muted); font-size:17px; line-height:1.65; margin:14px 0 26px; max-width:740px; }}
.card {{ background:var(--panel); border:1px solid var(--line); border-radius:14px; padding:18px 20px; margin:14px 0; }}
.card h2 {{ font-size:20px; margin:0 0 6px; }}
.card .sub {{ color:var(--muted); font-size:14px; line-height:1.6; margin:0 0 12px; }}
.actions {{ display:flex; gap:10px; flex-wrap:wrap; }}
.btn {{ display:inline-block; background:linear-gradient(135deg,var(--accent2),#5b4df0);
        color:#fff; text-decoration:none; padding:13px 20px; border-radius:12px;
        font-size:15px; font-weight:600; box-shadow:0 8px 24px #2f7cf633; }}
.btn:hover {{ filter:brightness(1.08); }}
.btn.alt {{ background:#1c2635; box-shadow:none; }}
.btn.alt:hover {{ background:#243247; }}
code {{ background:#1b2230; padding:2px 6px; border-radius:6px; font-size:13px; }}
a {{ color:#8cc4ff; }}
.note {{ background:#13202a; border-left:3px solid var(--accent); padding:14px 16px;
         border-radius:10px; color:#c8d2e0; line-height:1.65; font-size:14px; margin:18px 0; }}
.meta {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(190px,1fr)); gap:12px; margin:20px 0 8px; }}
.mcard {{ background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:12px 14px; }}
.mcard .k {{ color:var(--muted); font-size:12px; text-transform:uppercase; letter-spacing:.6px; }}
.mcard .v {{ margin-top:5px; font-size:14px; word-break:break-all; }}
ol, ul {{ padding-left:22px; line-height:1.85; color:#d6dbe6; }}
.foot {{ margin-top:40px; padding-top:18px; border-top:1px solid var(--line);
         color:var(--muted); font-size:13px; line-height:1.7; }}
</style>
</head>
<body>
<div class="wrap">
  <div class="head">
    <img class="logo" src="/logo.png" alt="Киберкит">
    <h1>Киберкит<span class="badge">{version}</span></h1>
  </div>
  <div class="lead">
    Киберкит — клиент для Windows и Android на ядре mihomo: собственный VPS
    (WireGuard/AmneziaWG), WARP, готовые правила маршрутизации, автозагрузка,
    трей и проверка ссылок с подбором рабочего маршрута.
  </div>

  <div class="card">
    <h2>Киберкит</h2>
    <p class="sub">Клиент для Windows и Android. Рабочий путь к недоступным сайтам, обновление из приложения, профиль выдаётся на сервере.</p>
    <div class="actions">
      <a class="btn" href="{setup_url}">Киберкит для Windows — установщик ({setup_mb} МБ)</a>
      <a class="btn alt" href="{win_url}">Windows — портативный zip ({win_mb} МБ)</a>
      <a class="btn alt" href="{apk_url}">Android — APK ({apk_mb} МБ)</a>
    </div>
  </div>

  <div class="card">
    <h2>Киберкит Админ</h2>
    <p class="sub">Управление сервером и клиентами: заявки, одобрение, отзыв, отчёты и диагностика ссылок. Windows x64 и Android.</p>
    <div class="actions">
      <a class="btn" href="{admin_url}">Киберкит Админ для Windows ({admin_mb} МБ)</a>
      {admin_android_btn}
    </div>
  </div>

  <div class="card">
    <h2>Киберкит Сервер</h2>
    <p class="sub">Серверная часть: control plane v2 (выдача профилей, заявки, отчёты, правила маршрутизации), AmneziaWG и Caddy.</p>
    <div class="actions">
      <a class="btn alt" href="{server_url}">Киберкит Сервер ({server_mb} МБ)</a>
    </div>
  </div>

  <div class="card">
    <h2>1С</h2>
    <p class="sub">Конфигурации и обновления 1С:Предприятие — страница со ссылками на скачивание.</p>
    <div class="actions">
      <a class="btn alt" href="/1c/">Открыть раздел 1С</a>
    </div>
  </div>

  <div class="note">
    <b>Установка Windows:</b> запустите установщик (права адКиберкитстратора не нужны),
    зарегистрируйтесь на сервере, дождитесь одобрения и нажмите «Подключиться».
    SmartScreen может предупредить — установщик пока без подписи.
    Android: установите APK, отметьте приложения через VPN и включите подключение.
  </div>

  <div class="meta">
    <div class="mcard"><div class="k">Версия</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Опубликовано</div><div class="v">{published}</div></div>
    <div class="mcard"><div class="k">Клиент Windows</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Клиент Android</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Киберкит Админ</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Киберкит Сервер</div><div class="v">{version}</div></div>
  </div>

  <h2>Обновления и материалы</h2>
  <ul>
    <li><a href="/guide.md">Инструкция</a></li>
    <li><a href="/latest.json">latest.json</a> — единый манифест релиза</li>
    <li><a href="/updates/windows/latest.json">updates/windows/latest.json</a></li>
    <li><a href="/updates/android/latest.json">updates/android/latest.json</a></li>
    <li><a href="/updates/admin/latest.json">updates/admin/latest.json</a></li>
    <li><a href="/updates/admin-android/latest.json">updates/admin-android/latest.json</a></li>
  </ul>

  <div class="foot">
    Киберкит {version}. Ядро mihomo распространяется по GPL-3.0 (лицензия и
    исходники — в комплекте клиента: <code>core/LICENSE</code>, <code>core/SOURCE-OFFER.txt</code>).
    Старые версии не поддерживаются и не обновляются.
  </div>
</div>
</body>
</html>
"""


def mb(value) -> str:
    try:
        size = int(value)
        return f"{size / 1048576:.1f}" if size >= 10 * 1048576 else f"{size / 1048576:.2f}"
    except Exception:
        return "?"


def main() -> int:
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    downloads = manifest.get("downloads", {})
    win = downloads.get("windows", {})
    admin = downloads.get("admin", {})
    server = downloads.get("server", {})
    android = downloads.get("android", {})
    version = str(manifest.get("version", "?"))
    published = str(manifest.get("published_at", ""))[:10]
    admin_android = admin.get("android") or {}
    admin_android_btn = (
        f'<a class="btn alt" href="{admin_android.get("url", "#")}">Киберкит Админ для Android — APK ({mb(admin_android.get("size"))} МБ)</a>'
        if admin_android.get("url") else ""
    )
    html = HTML.format(
        version=version,
        published=published,
        setup_url=win.get("setup", win.get("zip", "#")),
        setup_mb=mb(win.get("setup_size")),
        win_url=win.get("zip", "#"),
        win_mb=mb(win.get("zip_size")),
        apk_url=android.get("url", "#"),
        apk_mb=mb(android.get("size")),
        admin_url=admin.get("url", "#"),
        admin_mb=mb(admin.get("size")),
        admin_android_btn=admin_android_btn,
        server_url=server.get("url", "#"),
        server_mb=mb(server.get("size")),
    )
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(html, encoding="utf-8", newline="\n")
    print("index:", OUT, len(html.encode("utf-8")), "bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
