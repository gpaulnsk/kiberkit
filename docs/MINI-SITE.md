# Киберкит Мини — сайт и обновления

Дата: 05.12.2026. Сайт: **https://kiberkit.duckdns.org/mini/**.
Ветка: `feat/kiberkit-mini`. Старый сайт кита (`/`) не изменён:
`latest.json` = 3.10.86, страница и релизы отвечают 200.

## Что опубликовано

| Файл | Назначение |
|---|---|
| `/mini/` | лендинг: версия, скачивание, инструкция, архив |
| `/mini/latest-mini.json` | манифест обновления (`version`, `url`, `sha256`, `size`, `core_sha256`, `published_at`) |
| `/mini/latest/kiberkit-mini-0.1.3.zip` | текущий релиз |
| `/mini/archive/<v>/` | до 3 предыдущих релизов |
| `/mini/releases/<v>/` | внутреннее хранилище, до 4 версий |
| `/mini/guide.md` | инструкция клиента (`mini\CLIENT-GUIDE-RU.md`) |
| `/mini/health.txt` | проверка доступности |
| `/mini/logo.png`, `logo-64.png` | логотип |

Хэш архива на странице не показывается: он нужен только апдейтеру и
лежит в `latest-mini.json` (`sha256`).

Текущий релиз: **0.1.3**, 22 497 479 байт, sha256
`CE59CF04097DFB056B8E7AFFB475138DE918050B993B6330F80A2F5CDFFA110C`,
29 файлов (добавлены окно, диагностика и их скрипты).

## Схема

```
https://kiberkit.duckdns.org/mini/           index.html
https://kiberkit.duckdns.org/mini/latest-mini.json
https://kiberkit.duckdns.org/mini/latest/kiberkit-mini-<v>.zip
https://kiberkit.duckdns.org/mini/archive/<v>/kiberkit-mini-<v>.zip
https://kiberkit.duckdns.org/mini/guide.md
```

Caddy (v2.6.2) на VPS:

```caddyfile
# Kiberkit Mini site (/mini/)
redir /mini /mini/ 308
handle_path /mini/* {
    root * /var/www/mini
    file_server
}
```

- Старый сайт остаётся на `root * /var/www/kit`; `/api/*` по-прежнему
  reverse_proxy на `127.0.0.1:8099` (lease/report/profile старого кита).
- Бэкап Caddyfile: `/etc/caddy/Caddyfile.bak-mini-20261205-050122`.
- Установка маршрута идемпотентна, с `caddy validate` и откатом:
  `tools\vps\caddy_mini_setup.py`.

## Обновление клиента

`Update-Kit.cmd` → `bin\update-kit.ps1`:

1. читает `https://kiberkit.duckdns.org/mini/latest-mini.json`;
2. сравнивает версию, проверяет `sha256` zip и `core_sha256`;
3. принимает только `https` (localhost разрешён для тестов);
4. делает бэкап `backups\kit-<версия>-<время>`;
5. останавливает ядро, заменяет программу, сохраняя `configs\`, `data\`,
   `logs\`, `backups\`, `settings.json`;
6. проверяет хэши `KiberkitMini.ps1`, `VERSION`, `bin\mini-lib.ps1`,
   `bin\update-kit.ps1` — при расхождении откатывается.

`-Check` — только проверка, `-Force` — переустановка, `-DryRun` — URL.

Важно: в 0.1.0/0.1.1 был баг `Copy-Item` (папка `bin` вкладывалась в
`bin\bin`). Эти сборки сняты с сайта; 0.1.2 копирует содержимое папок и
проверяет хэши. Клиентам с 0.1.0/0.1.1 нужно скачать 0.1.2 вручную.

## Публикация новой версии

1. Поднять `mini\VERSION` (например, `0.1.3`).
2. Запустить:

   ```powershell
   powershell -File tools\publish_mini_site.ps1
   ```

   Скрипт собирает zip (`make_mini_zip.ps1`), генерирует страницу
   (`make_mini_site.py`), загружает файлы на VPS, раскладывает
   `latest/`, `archive/`, `releases/`, проверяет sha256 и старый сайт.
3. `-NoBuild` — перепубликовать страницу без пересборки zip.
4. `-SetupCaddy` — добавить маршрут `/mini/` (нужно один раз; повторно
   безопасно).

Архив: 3 версии в `archive/`, 4 в `releases/`; страница показывает
предыдущие версии.

## Проверки

| Проверка | Результат |
|---|---|
| `/mini/` | 200, консоль браузера без ошибок |
| `/mini/latest-mini.json` | 0.1.3, sha256 совпал |
| `/mini/latest/kiberkit-mini-0.1.3.zip` | 200, 22 497 479 байт |
| Скачанный zip | sha256 `CE59CF...110C` совпал с манифестом |
| `/mini/guide.md`, `health.txt` | 200 |
| Старый сайт `/`, `/latest.json` | 200, версия 3.10.86 |
| `Update-Kit -Check` (default) | `AVAILABLE` (0.1.3) |
| E2E 0.1.2 → 0.1.3 через прод | `UPDATED`, окно и бинарники на месте, configs/data сохранены, бэкап 0.1.2 |
| Caddy | `validate` + `reload` OK, маршрут `/mini/` |

## Откат

- Маршрут: восстановить `/etc/caddy/Caddyfile.bak-mini-20261205-050122`,
  `systemctl reload caddy`, проверить `/` и `/latest.json`.
- Релиз: вернуть предыдущий zip из `/var/www/mini/releases/<v>/` в
  `latest/`, обновить `latest-mini.json`. Для клиентов версия в манифесте
  должна быть выше их текущей.

## Безопасность

- Сайт статический; профили, токены и приватные ключи не публикуются.
- API остаётся прежним (`/api/lease`, `/api/report`, `/api/profile`).
- Ядро и GPL-текст входят в zip; ссылки на исходники — `core\SOURCE-OFFER.txt`.

## Ограничения

- Сайт живёт в пути `/mini/` на общем домене; отдельный поддомен
  потребует токен DuckDNS.
- Публикация ручная, без админки и авто-деплоя.
- Подпись exe и живой прогон с реальным token — следующие шаги.

## Файлы

- `tools\make_mini_site.py` — генератор страницы и служебных файлов.
- `tools\publish_mini_site.ps1` — сборка, загрузка, архив, проверки.
- `tools\vps\caddy_mini_setup.py` — маршрут Caddy с бэкапом и откатом.
- `mini\CLIENT-GUIDE-RU.md` — инструкция, публикуется как `guide.md`.
