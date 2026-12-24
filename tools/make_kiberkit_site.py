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

WINDOWS_LOGO = """<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M3 5.4 10.6 4.3v7.1H3V5.4Zm8.6-1.2L21 3v8.4h-9.4V4.2ZM3 12.4h7.6v7L3 18.4v-6Zm8.6 0H21V21l-9.4-1.4v-7.2Z"/></svg>"""

ANDROID_LOGO = """<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M17.6 9.48l1.84-3.18a.5.5 0 0 0-.86-.5l-1.9 3.29a11.4 11.4 0 0 0-9.36 0l-1.9-3.29a.5.5 0 0 0-.86.5l1.84 3.18A10.1 10.1 0 0 0 1 18h22a10.1 10.1 0 0 0-5.4-8.52ZM7 15.25a1.25 1.25 0 1 1 0-2.5 1.25 1.25 0 0 1 0 2.5Zm10 0a1.25 1.25 0 1 1 0-2.5 1.25 1.25 0 0 1 0 2.5Z"/></svg>"""

HTML = """<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="icon" type="image/png" href="/logo-64.png">
<title>Kiberkit — скачать</title>
<style>
:root {{ color-scheme: dark; --bg:#0b1018; --panel:#131b28; --line:#223047;
         --text:#edf2fa; --muted:#9aa8bd; --accent:#45c2a8;
         --win:#2f86ff; --win2:#0e5bd8; --android:#2ec566; --android2:#138f45; }}
* {{ box-sizing:border-box; }}
body {{ margin:0; min-height:100vh;
        background:radial-gradient(1000px 560px at 18% -12%, #143653 0%, var(--bg) 58%);
        color:var(--text); font-family:"Segoe UI",-apple-system,Roboto,sans-serif; }}
.wrap {{ max-width:900px; margin:0 auto; padding:48px 20px 64px; }}
.head {{ display:flex; align-items:center; gap:18px; margin-bottom:10px; }}
.logo {{ width:76px; height:76px; border-radius:20px; box-shadow:0 8px 30px #0008; }}
h1 {{ font-size:36px; margin:0; letter-spacing:-.6px; }}
.badge {{ display:inline-block; margin-left:10px; padding:4px 10px; border-radius:999px;
          background:#173f38; color:#7fe3cc; font-size:13px; vertical-align:middle; }}
.lead {{ color:var(--muted); font-size:17px; line-height:1.65; margin:14px 0 26px; max-width:740px; }}
.card {{ background:var(--panel); border:1px solid var(--line); border-radius:16px;
         padding:20px 22px; margin:14px 0; }}
.card h2 {{ font-size:21px; margin:0 0 6px; }}
.card .sub {{ color:var(--muted); font-size:14px; line-height:1.6; margin:0 0 16px; }}
.actions {{ display:flex; flex-direction:column; gap:12px; max-width:560px; }}
.btn {{ display:flex; align-items:center; gap:14px; width:100%; padding:14px 18px;
        border-radius:14px; color:#fff; text-decoration:none; font-size:16px; font-weight:700;
        line-height:1.2; transition:transform .15s ease, filter .15s ease, box-shadow .15s ease; }}
.btn:hover {{ transform:translateY(-1px); filter:brightness(1.06); }}
.btn:focus-visible {{ outline:3px solid #fff; outline-offset:3px; }}
.btn .os {{ flex:0 0 42px; width:42px; height:42px; display:grid; place-items:center;
            border-radius:10px; background:rgba(255,255,255,.16); }}
.btn .os svg {{ width:25px; height:25px; display:block; }}
.btn .label {{ display:flex; flex-direction:column; gap:3px; min-width:0; }}
.btn .title {{ font-size:17px; }}
.btn .sub {{ font-size:13px; font-weight:500; color:rgba(255,255,255,.84); }}
.btn.win {{ background:linear-gradient(135deg,var(--win),var(--win2)); box-shadow:0 10px 26px #1c6ff040; }}
.btn.apk {{ background:linear-gradient(135deg,var(--android),var(--android2)); box-shadow:0 10px 26px #1b9e5040; }}
.btn.portable {{ background:#212b3a; border:1px solid #35445c; color:#d7e0ee;
                 box-shadow:none; font-weight:600; }}
.btn.portable .os {{ background:#2c394d; color:#b7c4d8; }}
.btn.portable .sub {{ color:#9aa8bd; }}
.btn.portable:hover {{ background:#283548; }}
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
@media (max-width:520px) {{
  .wrap {{ padding:32px 16px 48px; }}
  .head {{ gap:14px; }}
  .logo {{ width:62px; height:62px; border-radius:16px; }}
  h1 {{ font-size:29px; }}
  .card {{ padding:18px 16px; }}
  .btn {{ padding:13px 14px; gap:12px; }}
}}
</style>
</head>
<body>
<div class="wrap">
  <div class="head">
    <img class="logo" src="/logo.png" alt="Kiberkit">
    <h1>Kiberkit<span class="badge">{version}</span></h1>
  </div>
  <div class="lead">
    Kiberkit — клиент для Windows и Android на ядре mihomo: собственный VPS
    (WireGuard/AmneziaWG), WARP, готовые правила маршрутизации, автозагрузка,
    трей и проверка ссылок с подбором рабочего маршрута.
  </div>

  <div class="card">
    <h2>Скачать Kiberkit</h2>
    <p class="sub">Клиент для Windows и Android. Рабочий путь к недоступным сайтам, обновление из приложения, профиль выдаётся на сервере.</p>
    <div class="actions">
      <a class="btn win" href="{setup_url}">
        <span class="os">{windows_logo}</span>
        <span class="label"><span class="title">Kiberkit для Windows</span><span class="sub">Установщик · {setup_mb} МБ</span></span>
      </a>
      <a class="btn apk" href="{apk_url}">
        <span class="os">{android_logo}</span>
        <span class="label"><span class="title">Kiberkit для Android</span><span class="sub">APK · {apk_mb} МБ</span></span>
      </a>
      <a class="btn portable" href="{win_url}">
        <span class="os">{windows_logo}</span>
        <span class="label"><span class="title">Kiberkit для Windows — портативный</span><span class="sub">ZIP-архив · {win_mb} МБ</span></span>
      </a>
    </div>
  </div>

  <div class="card">
    <h2>1С</h2>
    <p class="sub">Конфигурации и обновления 1С:Предприятие — страница со ссылками на скачивание.</p>
    <div class="actions">
      <a class="btn portable" href="/1c/">
        <span class="label"><span class="title">Открыть раздел 1С</span><span class="sub">Материалы и обновления 1С</span></span>
      </a>
    </div>
  </div>

  <div class="note">
    <b>Установка Kiberkit для Windows:</b> запустите установщик (права администратора не нужны),
    зарегистрируйтесь на сервере, дождитесь одобрения и нажмите «Подключиться».
    SmartScreen может предупредить — установщик пока без подписи.
    Android: установите APK, отметьте приложения через VPN и включите подключение.
  </div>

  <div class="meta">
    <div class="mcard"><div class="k">Версия</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Опубликовано</div><div class="v">{published}</div></div>
    <div class="mcard"><div class="k">Клиент Windows</div><div class="v">{version}</div></div>
    <div class="mcard"><div class="k">Клиент Android</div><div class="v">{version}</div></div>
  </div>

  <h2>Обновления и материалы</h2>
  <ul>
    <li><a href="/guide.md">Инструкция</a></li>
    <li><a href="/latest.json">latest.json</a> — единый манифест релиза</li>
    <li><a href="/updates/windows/latest.json">updates/windows/latest.json</a></li>
    <li><a href="/updates/android/latest.json">updates/android/latest.json</a></li>
  </ul>

  <div class="foot">
    Kiberkit {version}. Ядро mihomo распространяется по GPL-3.0 (лицензия и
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
    android = downloads.get("android", {})
    version = str(manifest.get("version", "?"))
    published = str(manifest.get("published_at", ""))[:10]
    html = HTML.format(
        version=version,
        published=published,
        setup_url=win.get("setup", win.get("zip", "#")),
        setup_mb=mb(win.get("setup_size")),
        win_url=win.get("zip", "#"),
        win_mb=mb(win.get("zip_size")),
        apk_url=android.get("url", "#"),
        apk_mb=mb(android.get("size")),
        windows_logo=WINDOWS_LOGO,
        android_logo=ANDROID_LOGO,
    )
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(html, encoding="utf-8", newline="\n")
    print("index:", OUT, len(html.encode("utf-8")), "bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
