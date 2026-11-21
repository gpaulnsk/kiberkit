# HANDOFF — КИБЕРПОРТАЛ // X

Дата: 18.11.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git, ветка `main`,
hub `kiberportal/main`). Версия кита: **3.10.19** (тексты без «ваш/шведский»,
автозакрытие предупреждения; сайт отдаёт 3.10.19).

Это первое, что читать в новой сессии. Журнал — `PROGRESS.md`, план автоматизации —
`docs\AUTOMATION-PLAN.md`, инструкция клиента — `docs\CLIENT-GUIDE-RU.md`.

## 1. Что сейчас работает

| Компонент | Состояние |
|---|---|
| Кит 3.10.1 | 20 профилей, **374 правила**; корень чистый, скрипты и автозапуск в `bin\` |
| Сайт раздачи | `https://kiberkit.duckdns.org` — версия **3.10.1** (DuckDNS → 46.226.165.226, Caddy 2.6.2) |
| Монитор WG | `kit-wg-monitor.timer` каждые 5 мин → `/opt/kit-wg-state.json`; `clients.py monitor` |
| Админка | `tools\admin.cmd` → `http://127.0.0.1:8098/` (Basic auth), таблица активности + действия |
| Выдача под ключ | `clients.py issue --slot N --name ... --apply` → клиент + профиль + ссылка/код + сообщение |
| Выдача профилей | `/p/<token>/clientN.zip` (срок + лимит скачиваний) и `/get` (одноразовый код); файлы в `/var/www/kit-private`, проверка в kit-api |
| Раскладка сайта | `/` (страница с логотипом), `/latest/` (текущий архив), `/archive/` (3 прошлые), `/latest.json`, `/guide.md` |
| Обновление | `kiberkit\update-kit.ps1` (sha256, бэкап, `-Rollback`), архив 2.8.1 = 70.8 МБ |
| Запуск | `kiberkit\Start.cmd` → `Start-All.ps1`: UAC → проверка версии → **диалог автозапуска кнопками** → старт → `READY` |
| Анализатор | `kiberkit\bin\analyzer.ps1`, три маршрута, вердикты, отчёт `bin\reports\report-*.json`, `-Send` на `/api/report` |
| Приём отчётов | VPS: `kit-api.service` (127.0.0.1:8099 за Caddy), токены `/opt/kit-tokens.json`, файлы `/opt/kit-inbox`, лимиты 200 КБ / 5 в час |
| Разбор | `tools\ingest_reports.py` → `artifacts\rule-proposals.md` |
| Telegram | `mtprotoproxy` на 2443/2053/10443, fake-TLS (`www.microsoft.com`), IPv4, middle-proxy, **21 пользователь** (paul + client3..22), в профиле `mtproto.txt`, в ките `tg-proxy.ps1` |
| VPS | 1 vCPU, ~3.1 ГБ RAM свободно, 4.5 ГБ диска; `amnezia-wg`, `amnezia-dns` (unhealthy), `amnezia-awg2` работают; `amnezia-xray` и `xray-reality` остановлены |

## 2. Ключевые файлы

| Файл | Роль |
|---|---|
| `rules\base.yaml` | единственный источник правил (372) |
| `tools\clients.py` | реестр клиентов: `import/list/add/show/revoke/rotate/export/sync/stats` |
| `tools\build_noprofile.py` | деградированный профиль `kiberkit\noprofile` (без VPS, правила → WARP) |
| `kiberkit\unpack-profile.ps1` | распаковка `configs\clientN.zip` при запуске (архив → `_used\`) |
| `kiberkit\Diagnostics.cmd` | одна кнопка: `analyzer.ps1 -Send` (отчёт владельцу) |
| `tools\vps\wg_monitor.py`, `deploy_monitor.sh` | серверный снимок активности WG каждые 5 мин |
| `tools\admin_server.py`, `admin.cmd` | локальная админка: таблица, отзыв, токен, ссылка, zip |
| `docs\TRAY-MENU.md` | аудит меню трея: что нажимать, что не трогать, откат |
| `tools\vps\report_api.py` | kit-api: отчёты, `/api/auth` (ссылки), `/api/claim` (коды) |
| `tools\vps\Caddyfile`, `get.html`, `deploy_delivery.sh` | маршруты `/p/*`, `/get` и установка на VPS |
| `data\clients.json` | реестр доступа (gitignore): ключи WG, токен, MTProto-секрет |
| `tools\build_profiles.py` | staging-сборка `build\profiles` (`--write`, `--verify`) |
| `tools\promote_profiles.ps1` | бэкап → проверка → пересборка раздачи; автооткат |
| `tools\rollback_profiles.ps1` | откат профилей |
| `tools\make_kit_zip.ps1` / `package_client_profiles.ps1` | архив кита / профили |
| `tools\publish_release.ps1` | публикация + `latest.json` + `index.html` + раскладка сайта |
| `tools\vps\site_layout.sh` / `make_site_index.py` | чистка сайта / генерация страницы |
| `tools\make_kit_tokens.py` | токены отчётов (в `configs\clientN\token.txt`) |
| `tools\provision_tg_secrets.py` | MTProto-секреты (в `configs\clientN\mtproto.txt`) |
| `tools\ingest_reports.py` | забор отчётов и предложения правил |
| `tools\field\*` | полевой комплект на флешку (make/field/collect/bring_back/preflight) |
| `SECRETS.local.md` | VPS, DuckDNS-токен, приватные ключи (gitignore) |

## 3. Проверки (факт на 18.11)

```
python tools\verify_kit.py            -> RESULT: PASS (20/20, 372 правила)
python tools\build_profiles.py --verify -> 20 built, 0 problem(s)
python tools\clients.py stats --dry-run -> источник: монитор VPS, 20 клиентов
python tools\clients.py monitor       -> 21 пир, client3 сегодня, «никогда» внизу
zip-профиль: configs\client22.zip -> распакован, выбран client22 (_used)
админка: http://127.0.0.1:8098/ -> 200, zip совпал, POST без CSRF -> 403
issue слот 23: exit 0, 3 TG-ссылки, пиры 22 -> 21 после revoke, токен 401
Start.bat при запущенном приложении: [SKIP] + инструкция выйти через трей
python tools\clients.py sync          -> WG/токены/MTProto синхронно, пиров 21
https://kiberkit.duckdns.org/latest.json -> version 3.2.0
/latest/kiberkit-3.2.0.zip            -> 200, 67.8 МБ, sha256 совпал
кит без профиля: bin\Start.bat --check -> noprofile\ (WARP only)
выдача: ссылка 200 (sha256 совпал), 3-е скачивание 410, код 200, повтор 404,
        6-я попытка 429, unshare -> 404; /get -> 200
/logo.png                             -> 200
api: неизвестный токен -> 401, отчёт с токеном -> 200 (файл в /opt/kit-inbox)
Telegram: 3 службы active, у клиента 11–13 соединений через 2053
```

## 4. Как продолжать (команды)

```powershell
cd C:\Temp\!OpenCode-Киберпортал
python tools\verify_kit.py                    # приёмка
python tools\build_profiles.py --write        # собрать staging после правки правил
powershell -File tools\promote_profiles.ps1   # применить + пересборка раздачи
powershell -File tools\publish_release.ps1    # выложить новую версию на сайт
```

Правка правил: только `rules\base.yaml` (в начало списка). Версия: `VERSION` +
`CHANGELOG.md`, затем тег `kiberkit-X.Y.Z` и пуш в hub.

## 5. Следующий шаг: перепроверка полевого теста (20.11)

Закрыты 3.0–3.7.0. Полевой тест 19.11: профиль 04 **не подключался**
(handshake 0), причина «нулевой реакции» — приложение уже работало, guard
молчал; исправлено в 3.7.0. Подробно — `docs\FIELD-TEST-2026-11-19.md`.

План на завтра:
1. Полностью выйти из приложения (трей → «Выход»), запустить `Start.cmd`.
2. Через 60–90 с: `python tools\clients.py monitor` — у слота 4 должен
   появиться handshake; `Diagnostics.cmd` — отчёт в `/opt/kit-inbox`.
3. Если handshake 0 — смотреть `bin\start.log`, `%APPDATA%\KiberportalX\profiles`,
   и что запуск был именно через `Start.cmd`.

Трей: пункты зашиты в приложение (Bett Box), настройки безопасные
(`trayEnhancement`/speed выключены, `mode=rule`, `tun=off`).
«Restart App» не применяет новый профиль — только `Exit` + `Start.cmd`.
Разбор — `docs\TRAY-MENU.md`.

Дальше по запросу: админка наружу, учёт MTProto, продление ссылок, подпись exe.

Порядок строгий, каждый этап с тегом и приёмкой.

## 6. Грабли (проверено на практике)

- **PowerShell 5.1 и UTF-8 без BOM**: любые `.ps1` — только ASCII; русский текст
  держать в отдельных `.txt`/`.md` и читать с `-Encoding UTF8`. Массовые замены
  в `.md` делать Python-ом, иначе файлы превращаются в «РџСЂ…».
- `$PSScriptRoot` **не работает в значениях `param()`** — вычислять после блока.
- В строках вида `"root@$Vps:/path"` PowerShell видит `$Vps:` как диск →
  писать `"root@${Vps}:/path"`.
- `.bat`/`.cmd` — только CRLF; `Copy-Item` с `\*` требует существующего каталога.
- `latest.json` должен быть **без BOM**, иначе `Invoke-RestMethod` отдаёт строку.
- Ядро кита не перечитывает профиль на лету: правки применяются
  `tools\apply_rutracker.ps1` (UAC-рестарт службы + GUI).
- Xray не используется: порты на ISP закрыты, узлы удалены из профилей.
- Telegram: без fake-TLS ТСПУ рвёт поток (было 1041 `FIN_WAIT1`); без
  `PREFER_IPV6=False` не работает медиа; без middle-proxy низкая скорость.
- **Не запускать KiberportalX из elevated-скрипта**: GUI поднимается без ядра,
  порт 7890 закрыт, YouTube/AI отваливаются. Только через `explorer.exe`/`Start.cmd`.
- **После рестарта кита OpenCode теряет прокси** — перезапускать через
  `OpenCode-Kiberkit.bat`; apply-скрипты делают это сами.
- Живой профиль владельца — слот 1 в `%APPDATA%\KiberportalX\profiles`;
  правило добавлять `tools\add_live_rule.py`, а не только в `rules\base.yaml`.
- Сайт: профили **не публикуются** (в них ключи); на сайте только кит и правила.

## 7. Незакрытые хвосты

- [ ] Обкатать на живом клиенте: `Start.cmd` (диалог автозапуска) →
  `analyzer.ps1 -Send` → `tg-proxy.ps1 add` → отчёт дошёл в `/opt/kit-inbox`.
- [ ] `amnezia-dns` на VPS — статус `unhealthy` (на Clash не влияет, но
  стоит либо починить, либо остановить).
- [ ] Подпись exe (SmartScreen) — отложено, нужен бюджет.
- [ ] Xray-транспорт на 443 — отложено (сейчас не нужен).

## 8. Предпочтения пользователя

- Русский, коротко, с числами и фактическими сигналами.
- Действия, требующие человека (UAC), выделять блоком **НУЖНО ОТ ТЕБЯ**.
- Сессия может оборваться при рестарте ядра — предупреждать и продолжать по
  `PROGRESS.md`/`HANDOFF.md`, а не по памяти.
- Компакция около 300k токенов; состояние всегда в файлах и git.
