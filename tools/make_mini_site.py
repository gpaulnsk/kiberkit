#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""make_mini_site.py - build the Kiberkit Mini site from the release manifest.

Inputs:
  artifacts/mini/latest-mini.json       release manifest (make_mini_zip.ps1)
  artifacts/mini/kiberkit-mini-*.zip    release archive
  artifacts/mini-site/archive_versions.txt   previous versions (optional)
  mini/CLIENT-GUIDE-RU.md              client guide
  assets/kit-logo*.png                  logo

Output: artifacts/mini-site/index.html, guide.md, health.txt, logos.
"""

from __future__ import annotations

import html
import json
import shutil
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MINI = ROOT / "mini"
ART = ROOT / "artifacts" / "mini"
SITE = ROOT / "artifacts" / "mini-site"
ASSETS = ROOT / "assets"

TEMPLATE = """<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="icon" type="image/png" href="logo-64.png">
<title>Киберкит Мини — скачать</title>
<style>
:root {{ color-scheme: dark; --bg:#0d1017; --panel:#151b26; --line:#243044;
         --text:#e9edf5; --muted:#96a0b5; --accent:#45c2a8; --accent2:#2f7cf6; }}
* {{ box-sizing:border-box; }}
body {{ margin:0; background:radial-gradient(900px 500px at 20% -10%, #17354a 0%, var(--bg) 55%);
        color:var(--text); font-family:"Segoe UI",-apple-system,Roboto,sans-serif; }}
.wrap {{ max-width:860px; margin:0 auto; padding:48px 20px 64px; }}
.head {{ display:flex; align-items:center; gap:18px; margin-bottom:10px; }}
.logo {{ width:76px; height:76px; border-radius:20px; box-shadow:0 8px 30px #0008; }}
h1 {{ font-size:34px; margin:0; letter-spacing:-.5px; }}
.badge {{ display:inline-block; margin-left:10px; padding:4px 10px; border-radius:999px;
          background:#173f38; color:#7fe3cc; font-size:13px; vertical-align:middle; }}
.lead {{ color:var(--muted); font-size:17px; line-height:1.65; margin:14px 0 26px; max-width:720px; }}
.btn {{ display:inline-block; background:linear-gradient(135deg,var(--accent2),#5b4df0);
        color:#fff; text-decoration:none; padding:16px 28px; border-radius:14px;
        font-size:19px; font-weight:600; box-shadow:0 10px 30px #2f7cf644; }}
.btn:hover {{ filter:brightness(1.08); }}
.actions {{ display:flex; gap:12px; flex-wrap:wrap; margin:22px 0 8px; }}
.btn.alt {{ background:linear-gradient(135deg,#1f8f78,#2f7cf6); box-shadow:0 10px 30px #1f8f7844; }}
.meta {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(190px,1fr)); gap:12px;
         margin:22px 0 8px; }}
.card {{ background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:12px 14px; }}
.card .k {{ color:var(--muted); font-size:12px; text-transform:uppercase; letter-spacing:.6px; }}
.card .v {{ margin-top:5px; font-size:14px; word-break:break-all; }}
code {{ background:#1b2230; padding:2px 6px; border-radius:6px; font-size:13px; }}
h2 {{ font-size:20px; margin:34px 0 12px; }}
ol, ul {{ padding-left:22px; line-height:1.85; color:#d6dbe6; }}
a {{ color:#8cc4ff; }}
.note {{ background:#13202a; border-left:3px solid var(--accent); padding:14px 16px;
         border-radius:10px; color:#c8d2e0; line-height:1.65; font-size:14px; margin:18px 0; }}
.muted {{ color:var(--muted); }}
.foot {{ margin-top:40px; padding-top:18px; border-top:1px solid var(--line);
         color:var(--muted); font-size:13px; line-height:1.7; }}
.grid2 {{ display:grid; grid-template-columns:1fr 1fr; gap:20px; }}
@media (max-width:640px) {{ .grid2 {{ grid-template-columns:1fr; }} h1 {{ font-size:28px; }} }}
</style>
</head>
<body>
<div class="wrap">
  <div class="head">
    <img class="logo" src="logo.png" alt="Киберкит Мини">
    <h1>Киберкит Мини<span class="badge">__VERSION__</span></h1>
  </div>
  <div class="lead">
    Лёгкий клиент на ядре mihomo (Clash.Meta): только системный прокси,
    без службы, без UAC и без Киберпортала X. MASQUE/WARP, WireGuard VPS,
    rule-providers, трей и Check-Site — в одном комплекте.
  </div>

  <div class="actions">
    <a class="btn" href="latest/__FILE__">Скачать Киберкит Мини (.zip, __SIZE_MB__ МБ)</a>
    <a class="btn alt" href="migrate/__MIGRATE_FILE__">Скачать переход с Киберкита (.zip, __MIGRATE_MB__ МБ)</a>
  </div>

  <div class="meta">
    <div class="card"><div class="k">Версия</div><div class="v">__VERSION__</div></div>
    <div class="card"><div class="k">Опубликовано</div><div class="v">__PUBLISHED__</div></div>
    <div class="card"><div class="k">Ядро</div><div class="v">mihomo __CORE__</div></div>
    <div class="card"><div class="k">Размер</div><div class="v">__SIZE_MB__ МБ</div></div>
  </div>

  <div class="note">
    <b>Перед распаковкой снимите блокировку архива:</b> правый клик по скачанному
    файлу → «Свойства» → внизу галочка <b>«Разблокировать»</b> → «ОК».
    Профиль клиента и token выдаются отдельно — на сайте их нет.
  </div>

  <div class="grid2">
    <div>
      <h2>Установка</h2>
      <ol>
        <li>Скачайте и распакуйте архив в любую папку.</li>
        <li>Положите профиль в <code>configs\\clientN\\profiles\\</code>.</li>
        <li>Положите <code>token.txt</code> рядом, если он выдан.</li>
        <li>Запустите <code>Start-Mini.cmd</code>.</li>
        <li>В трее выберите профиль и нажмите «Запустить».</li>
      </ol>
    </div>
    <div>
      <h2>Обновление</h2>
      <ol>
        <li><code>Update-Kit.cmd</code> — обновить программу.</li>
        <li>Трей → «Обновить профиль» — обновить профиль.</li>
        <li>Перезапустить <code>Start-Mini.cmd</code>.</li>
      </ol>
      <div class="muted">Ключи, логи и настройки при обновлении сохраняются.</div>
    </div>
  </div>

  <h2>Переход с Киберкита</h2>
  <p>
    Пакет миграции: <a href="migrate/kiberkit-mini-migrate-__VERSION__.zip">kiberkit-mini-migrate-__VERSION__.zip</a>.
    Распакуйте и запустите <code>1-UPGRADE-TO-MINI.cmd</code> — аргументы не нужны,
    Windows один раз спросит разрешение. Если что-то не работает — <code>2-SEND-DIAGNOSTICS.cmd</code>,
    откат — <code>3-ROLLBACK.cmd</code>. Инструкция — в архиве.
  </p>

  <h2>Что внутри</h2>
  <ul>
    <li>mihomo __CORE__ (windows-amd64-compatible), GPL-3.0, исходники по тегу.</li>
    <li>Трей: старт/стоп, профиль, системный прокси, автозапуск, логи.</li>
    <li>Check-Site: проверка сайта через прокси, напрямую и по DNS.</li>
    <li>Аренда профиля, отчёты и обновление профиля по token.</li>
    <li>Установка из zip, без службы, драйвера и повышения прав.</li>
  </ul>

  <h2>Старые версии</h2>
  <ul>__ARCHIVE__</ul>

  <h2>Для разработки</h2>
  <ul>
    <li><a href="latest-mini.json">latest-mini.json</a> — служебный манифест обновления</li>
    <li><a href="guide.md">guide.md</a> — инструкция клиента</li>
    <li><a href="health.txt">health.txt</a> — проверка доступности</li>
  </ul>

  <div class="foot">
    Киберкит Мини __VERSION__ · ядро mihomo __CORE__ · GPL-3.0 (текст в архиве:
    <code>core\\LICENSE</code>, <code>core\\SOURCE-OFFER.txt</code>).<br>
    Профили и токены не публикуются. Сайт статический, без внешних скриптов.
  </div>
</div>
</body>
</html>
"""


def version_key(value: str):
    parts = []
    for p in value.replace("-", ".").split("."):
        parts.append(int(p) if p.isdigit() else 0)
    return tuple(parts)


def read_archive_versions(current: str):
    f = SITE / "archive_versions.txt"
    versions = []
    if f.is_file():
        for line in f.read_text(encoding="utf-8").splitlines():
            v = line.strip()
            if v and v != current:
                versions.append(v)
    return sorted(set(versions), key=version_key, reverse=True)


def main() -> int:
    manifest = json.loads((ART / "latest-mini.json").read_text(encoding="utf-8-sig"))
    version = str(manifest["version"])
    file_name = str(manifest["file"])
    zip_path = ART / file_name
    if not zip_path.is_file():
        raise SystemExit("release zip not found: %s" % zip_path)

    SITE.mkdir(parents=True, exist_ok=True)
    sha = str(manifest.get("sha256", "")).upper()
    size_mb = round((manifest.get("size") or zip_path.stat().st_size) / 1048576, 1)
    published = str(manifest.get("published_at", ""))[:10]
    core = str(manifest.get("core_version", "")).replace("v", "")
    versions = read_archive_versions(version)
    migrate_file = "kiberkit-mini-migrate-%s.zip" % version
    migrate_path = ART / "migrate" / migrate_file
    migrate_mb = round(migrate_path.stat().st_size / 1048576, 1) if migrate_path.is_file() else 0

    if versions:
        items = "\n".join(
            '    <li><a href="archive/%s/kiberkit-mini-%s.zip">%s</a></li>' % (v, v, html.escape(v))
            for v in versions[:3]
        )
    else:
        items = '    <li class="muted">нет</li>'

    page = TEMPLATE
    for key, value in {
        "__VERSION__": html.escape(version),
        "__FILE__": html.escape(file_name),
        "__SIZE_MB__": str(size_mb),
        "__PUBLISHED__": html.escape(published or "—"),
        "__CORE__": html.escape(core),
        "__MIGRATE_FILE__": html.escape(migrate_file),
        "__MIGRATE_MB__": str(migrate_mb) if migrate_mb else "?",
        "__ARCHIVE__": items,
    }.items():
        page = page.replace(key, value)
    page = page.replace("{{", "{").replace("}}", "}")
    (SITE / "index.html").write_text(page, encoding="utf-8", newline="\n")

    guide = MINI / "CLIENT-GUIDE-RU.md"
    if guide.is_file():
        shutil.copyfile(guide, SITE / "guide.md")
    (SITE / "health.txt").write_text("ok\n", encoding="utf-8", newline="\n")

    for name in ("kit-logo.png", "kit-logo-64.png"):
        src = ASSETS / name
        if src.is_file():
            dst = "logo.png" if name == "kit-logo.png" else "logo-64.png"
            shutil.copyfile(src, SITE / dst)

    print("site:", SITE / "index.html", len(page.encode("utf-8")), "bytes")
    print("version:", version, "sha256:", sha, "size:", size_mb, "MB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
