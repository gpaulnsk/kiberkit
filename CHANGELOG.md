# CHANGELOG — киберкит

Формат: `KIBERKIT <мажор>.<минор>.<патч> + rules.<N>`, где N — число правил в профиле.
Тег = принятое состояние. Details — `PROGRESS.md`, `docs\TG-PROXY.md`,
`docs\PORTABLE-FIELD-PLAN.md`.

## 2.7.2 — 18.11.2026 (сайт: страница загрузки вместо файлопомойки)

- Корень сайта больше не листинг: генерируется `index.html` — «Скачать киберкит»,
  версия, число правил, sha256, инструкция, список старых версий.
- Раскладка: `/latest/kiberkit-<v>.zip` (только текущая версия),
  `/archive/<v>/` (не больше 3 предыдущих), `/releases/<v>/` (внутреннее
  хранилище, чистится до 4 версий), `latest.json`, `guide.md`, `health.txt`.
- `tools\vps\site_layout.sh` — раскладка и чистка на сервере;
  `tools\make_site_index.py` — генерация страницы из манифеста и списка архива;
  `publish_release.ps1` вызывает оба шага и проверяет результат по HTTPS.
- В Caddy включён `file_server` без `browse` — каталоги больше не открываются
  списком.

## 2.7.1 — 18.11.2026 (клиентский гайд, установка в любую папку)

- `docs\FIELD-GUIDE-RU.md` → **`docs\CLIENT-GUIDE-RU.md`** (это инструкция
  клиента, а не только полевого выезда); все ссылки обновлены, копия на сайте —
  `guide.md`.
- В гайд добавлен раздел «Куда распаковать»: кит работает из **любой папки**
  (пробелы и кириллица допустимы), ограничения — не в OneDrive/сетевую папку,
  путь < 150 символов, один кит на машину.
- Проверено на `C:\Temp\Тест Папка\kiberkit`: `Start-All.ps1 -DryRun` →
  `client: client3`, `up to date`, `route: Ethernet 4`, `READY`.
- Скрипты кита используют только `$PSScriptRoot` / `%~dp0` — жёстких путей нет.

## 2.7.0 — 18.11.2026 (один клик)

- `kiberkit\Start-All.ps1` + `kiberkit\Start.cmd`: один двойной клик делает всё —
  запрос UAC, проверка версии и автообновление, установка автозапуска (HKCU Run),
  запуск кита, ожидание `127.0.0.1:7890`, итоговый статус (`READY: kit X, client Y`).
- Флаги: `-Quiet` (режим автозапуска), `-NoUpdate`, `-NoAutostart`, `-DryRun`.
- Инструкция клиента сокращена: `Start.cmd` вместо «PowerShell → cd → Start.bat».
- Проверено на копии комплекта: `client: client3`, `site: 2.6.0`, `up to date`,
  `port 7890: True`, `route: Ethernet 4`, `READY`.

## 2.6.0 — 18.11.2026 (Telegram-прокси в ките)

- **Персональные MTProto-секреты:** у каждого клиента свой (`tools\provision_tg_secrets.py`),
  на VPS `USERS` = 21 запись (владелец `paul` + `client3…client22`), три инстанса
  (2443/2053/10443) перезапущены, `active`.
- В профиль клиента добавлен `mtproto.txt`: три `tg://`-ссылки (fake-TLS,
  порт 2443/2053/10443) — едет внутри `clientN.zip`.
- `kiberkit\tg-proxy.ps1`: `status` (какой прокси реально используется, по сокетам
  Telegram), `add` (открыть три ссылки), `port N` (одна ссылка).
- В архив кита добавлены `update-kit.ps1` и `tg-proxy.ps1` (103 записи).
- Расчёт нагрузки: 1 vCPU, load ~0.2, прокси держит 11–13 соединений и ~70 МБ
  за 10 часов; запас для 20 клиентов есть (порог — 30–40 Мбит устойчиво или
  CPU > 60 %).

## 2.5.0 — 18.11.2026 (приём отчётов; чистый semver)

- **Схема версий упрощена:** `2.5.0` без суффикса `+rNNN`. Число правил и их
  хеш теперь живут в `latest.json` (`rules`, `rules_sha256`), а не в номере
  версии — иначе каждая правка правила меняла «версию» без изменения кода.
  Старые теги `kiberkit-2.x.y-rNNN-*` остаются в истории.
- Приём отчётов: `POST /api/report` (Caddy → локальный сервис),
  токен клиента в заголовке, лимит размера и частоты, файлы в `/opt/kit-inbox`.
- `tools\make_kit_tokens.py` — персональные токены клиентов (VPS + локально).
- `tools\ingest_reports.py` — сбор отчётов и предложения правил.

## 2.4.0+r372 — 18.11.2026 (обновление у клиента)

Тег: `kiberkit-2.4.0-r372-updater`.

- `kiberkit\update-kit.ps1`: читает `latest.json`, сравнивает версии,
  скачивает архив, сверяет **sha256**, делает бэкап, заменяет программу, скрипты,
  анализатор и правила, **сохраняя `configs\clientN`** (ключи клиента), запускает
  кит и ждёт `127.0.0.1:7890`. При любой ошибке — восстановление из бэкапа.
- Режимы: `-Check` (только сравнить), `-DryRun` (скачать и проверить сумму),
  `-Force` (переустановить ту же версию), `-Rollback` (вернуть последний бэкап).
- `latest.json` на сайте теперь без BOM (PS 5.1 иначе читает манифест как строку).
- Проверено: `local 2.3.0` vs `site 2.3.0` → `up to date`; `-DryRun -Force` →
  загрузка 67.6 МБ, `sha256 ok`, без изменений на диске.

## 2.3.0+r372 — 18.11.2026 (сайт раздачи)

Тег: `kiberkit-2.3.0-r372-site`.

- Домен: **`kiberkit.duckdns.org`** → `46.226.165.226` (DuckDNS, токен в
  `SECRETS.local.md`).
- VPS: **Caddy 2.6.2** (пакет Ubuntu), автозапуск, каталог `/var/www/kit`,
  HTTPS через Let's Encrypt (HTTP-01 на 80). 443 освобождён: контейнеры
  `amnezia-xray` и `xray-reality` остановлены и сняты с автозапуска.
- Структура сайта: `/latest.json` + `/releases/<version>/kiberkit-<version>.zip`
  + `/releases/<version>/profiles/clientN.zip` + `SHA256SUMS`.
- `tools\publish_release.ps1` — сборка раздачи, манифест с sha256, загрузка по
  scp, проверка через HTTPS (`PUBLISH OK`).
- Проверено с клиента: `https://kiberkit.duckdns.org/health.txt` = 200,
  архив 70.8 МБ отдаётся (200, Content-Length), sha256 совпадает с манифестом.
- Скрипты: `tools\vps\setup_caddy.sh`, `tools\vps\Caddyfile`.

## 2.2.1+r372 — 18.11.2026 (Xray убран)

Тег: `kiberkit-2.2.1-r372-no-xray`.

- Из всех 20 профилей удалены узлы Xray/VLESS: остался только WireGuard,
  группа `ChatGPT-Швеция` = один WG-узел (7 прокси вместо 8).
- `tools\remove_xray.py` — идемпотентный скрипт удаления, бэкапы в
  `settings-backup-3110\xray-removed-<дата>\`.
- `tools\verify_kit.py` больше не требует Xray (проверка PASS 20/20).
- На VPS контейнер `xray-reality` **остановлен** и снят с автозапуска
  (`docker update --restart=no`), порт 8443 освобождён.
- Локальная папка `client-configs\` перенесена в
  `settings-backup-3110\xray-archived\client-configs\` (в git её и не было).
- Причина: транспорт Xray на этом ISP не работает (порты закрыты), узел только
  путал профили и увеличивал размер.

## 2.2.0+r372 — 18.11.2026 (анализатор у клиента)

Тег: `kiberkit-2.2.0-r372-analyzer`.

- `kiberkit\analyzer.ps1` — только чтение: проверяет кит (7890), маршрут до VPS,
  DNS и список ресурсов по трём путям (кит / напрямую / VPS), выдаёт вердикт
  `ok / needs-direct / needs-vps / dead / antibot`, пишет
  `report-<client>-<ts>.json` и умеет отправлять его на сайт (`-Send -Server -Token`).
- Анализатор и файл `VERSION` теперь входят в архив кита (100 записей).
- Проверено локально: 10 контрольных доменов → `problems: 0 of 10`,
  отчёт создан.
- Схема версий и план — `docs\ROADMAP.md`, `docs\REMOTE-DISTRIBUTION-PLAN.md`.

## 2.1.0+r372 — 18.11.2026 (полу-переносимая платформа)

Тег: `kiberkit-2.1.0-r372-portable`. Правила и ключи разделены, появился
полевой комплект на флешке.

- `rules\base.yaml` — единственный источник правил (**372**), в git.
- `tools\build_profiles.py` — сборка профилей из базы в staging `build\profiles\`
  (dry-run по умолчанию, `--write`, `--verify`).
- `tools\promote_profiles.ps1` — бэкап → копирование → проверка (`--no-dist`) →
  пересборка раздачи → полная проверка; при сбое автоматический откат.
- `tools\rollback_profiles.ps1` — ручной откат профилей из бэкапа.
- `opencode.json` — проектный конфиг (skills + AGENTS.md), чтобы проект был
  самодостаточен на чужой машине.
- `tools\field\make_field_kit.ps1` — полевой комплект на флешку (146 МБ:
  проект, кит с одним профилем, правила, скрипты сбора и возврата).
- `tools\field\collect.ps1` — диагностика в `reports\field-<host>-<дата>.zip`.
- `tools\field\bring_back.ps1` — коммит ветки `field/<client>-<дата>`, push в
  исходный репозиторий или офлайн-патч, `-Clean` для очистки флешки.
- `docs\FIELD-CYCLE.md` — короткая инструкция полевого цикла.
- Проверено локально: build → promote (PASS) → сборка комплекта → collect (zip)
  → правка правил → коммит + офлайн-патч.

## 2.0.0+r372 — 18.11.2026 (baseline)

Первое версионированное состояние кита перед переводом на полу-переносимую
платформу. Тег: `kiberkit-2.0.0-r372-baseline`.

- Приложение: `KiberportalX 2.0.1+2026081265`.
- 20 профилей, **372 правила**, блок `rules:` идентичен во всех (hash `da69401c78a2`).
- Маршрутизация: OpenCode → VPS, Дзен и `egegesh.ru`/`myttk.ru` → DIRECT,
  `rutracker.org` + 280 доменов → VPS, 32 домена → DIRECT.
- Раздача: `kiberkit-client-distr\kiberkit-distr\kiberkit-*.zip` +
  `client-profiles\clientN.zip` (20 шт.).
- Telegram: собственный MTProto-прокси на VPS (порты 2443/2053/10443,
  fake-TLS, middle-proxy) — `docs\TG-PROXY.md`.
- Инструменты: `tools\lists_sync.py` (реестр), `tools\verify_kit.py`,
  `tools\build_profiles.py` появляется в 2.1.0.
