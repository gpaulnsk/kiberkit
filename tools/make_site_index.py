#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""make_site_index.py - build the landing page for kiberkit.duckdns.org.

Inputs (written by tools/publish_release.ps1):
  artifacts/site/latest.json          - manifest of the current release
  artifacts/site/archive_versions.txt - archive versions, newest first

Output: artifacts/site/index.html (UTF-8, no BOM).
"""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "artifacts" / "site"

HTML = """<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="icon" type="image/png" href="/logo-64.png">
<title>Киберкит — скачать</title>
<style>
  body {{ font-family: -apple-system, Segoe UI, Roboto, sans-serif; margin: 0;
         background: #0f1115; color: #e8e8ea; }}
  .wrap {{ max-width: 760px; margin: 0 auto; padding: 48px 20px; }}
  h1 {{ font-size: 30px; margin: 0 0 8px; }}
  .head {{ display: flex; align-items: center; gap: 16px; margin-bottom: 8px; }}
  .logo {{ width: 72px; height: 72px; border-radius: 18px; }}
  .sub {{ color: #9aa0aa; margin-bottom: 28px; }}
  .btn {{ display: inline-block; background: #2f7cf6; color: #fff; text-decoration: none;
          padding: 16px 26px; border-radius: 12px; font-size: 19px; font-weight: 600; }}
  .btn:hover {{ background: #3f8bff; }}
  .meta {{ margin: 18px 0 30px; color: #9aa0aa; font-size: 14px; line-height: 1.7; }}
  code {{ background: #1b1f27; padding: 2px 6px; border-radius: 6px; }}
  h2 {{ font-size: 19px; margin: 32px 0 10px; }}
  ul {{ padding-left: 20px; line-height: 1.8; }}
  a {{ color: #7fb2ff; }}
  .note {{ background: #151a22; border-left: 3px solid #2f7cf6; padding: 12px 16px;
           border-radius: 8px; color: #c8ccd4; font-size: 14px; line-height: 1.6; }}
</style>
</head>
<body>
<div class="wrap">
  <div class="head">
    <img class="logo" src="/logo.png" alt="Киберкит">
    <h1>Киберкит {version}</h1>
  </div>
  <div class="sub">Правил в профиле: {rules} · опубликовано {published}</div>

  <a class="btn" href="{kit_url}">Скачать киберкит (.zip, {size_mb} МБ)</a>

  <div class="meta">
    Инструкция: <a href="/guide.md">guide.md</a> ·
    манифест: <a href="/latest.json">latest.json</a>
  </div>

  <div class="note">
    <b>Перед распаковкой снимите блокировку архива:</b> правый клик по скачанному файлу →
    «Свойства» → внизу галочка <b>«Разблокировать»</b> → «ОК». Потом распакуйте в любую папку,
    положите свой профиль в <code>\\configs\\</code> и запустите <code>Start.cmd</code>.
    При первом запуске кит спросит кнопками: добавлять его в автозапуск или нет.
    Профиль клиента присылается отдельно — на сайте его нет.
  </div>

  <h2>Старые версии</h2>
  <ul>
{archive_items}
  </ul>

  <h2>Для разработки</h2>
  <ul>
    <li><a href="/latest.json">latest.json</a> — версия, число правил, дата публикации</li>
    <li><a href="/guide.md">guide.md</a> — инструкция по установке, обновлению и правке правил</li>
    <li><a href="/health.txt">health.txt</a> — проверка доступности</li>
  </ul>
</div>
</body>
</html>
"""


def main() -> int:
    manifest = json.loads((SITE / "latest.json").read_text(encoding="utf-8"))
    arch_file = SITE / "archive_versions.txt"
    versions = []
    if arch_file.is_file():
        versions = [v.strip() for v in arch_file.read_text(encoding="utf-8").splitlines() if v.strip()]

    items = []
    for v in versions[:3]:
        items.append('    <li><a href="/archive/%s/kiberkit-%s.zip">%s</a></li>' % (v, v, v))
    if not items:
        items.append("    <li>нет</li>")

    kit = manifest.get("kit", {})
    html = HTML.format(
        version=manifest.get("version", "?"),
        rules=manifest.get("rules", "?"),
        published=(manifest.get("published_at", "") or "")[:10],
        kit_url=kit.get("url", "#"),
        size_mb=round((kit.get("size") or 0) / 1048576, 1),
        sha=kit.get("sha256", "?"),
        archive_items="\n".join(items),
    )
    out = SITE / "index.html"
    out.write_text(html, encoding="utf-8", newline="\n")
    print("index:", out, len(html.encode("utf-8")), "bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
