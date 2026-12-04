# HANDOFF — КИБЕРПОРТАЛ // X (кит)

Дата: 3.12.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git `main`, hub
`kiberportal/main`). Кит: **3.10.86**, сайт `https://kiberkit.duckdns.org`.
Журнал — `PROGRESS.md` (этапы 3.10.69–3.10.86); сборка — `docs\BUILDS.md`;
клиентская инструкция — `docs\CLIENT-GUIDE-RU.md`; Telegram — `docs\TG-PROXY.md`.

## 1. Что работает

| Компонент | Состояние |
|---|---|
| Кит | 3.10.86; base 394, клиенты 394, live 408 (YouTube VPS override); архив 3.10.85/84/83 |
| Запуск | `Start.cmd` → `bin\Start-All.ps1`; автозапуск по галочке; UAC только при ремонте службы; трей (`silentLaunch`) |
| Обновление | `update.bat` (UAC): kit + профиль по токену (`/api/profile`), бэкап, `profile-version.txt`; ключи сохраняются |
| Служба | `KiberportalXHelperService`, env `HELPER_AUTH_KEY/SERVICE_NAME/PIPE_NAME` |
| Ядро | v1 (GOAMD64=v1, `appshubcc/Bettbox@714130a`); helper и `app.so` пропатчены; `verify_binaries` PASS |
| Аренда | `/api/lease`; TTL 15 мин, heartbeat 5 мин, release; 409/401 → WARP-фолбэк |
| Отчёты | `kind=start/applog/support`; `uac_last`, `service`, `prefs_auto`; лимит 30/час |
| Диагностика | `Check-Site.cmd`: URL из буфера, kit/direct время+DNS, поддомены и зависимости; `kind=resource`; `ingest_reports.py` показывает `slow`. Старый `Diagnostics.cmd` удалён |
| Деинсталлятор | этапы `[1/9]…[9/9]`, два GUI-окна; kit-архив без старых zip/`profiles`/`settings.json`; cleanup оставляет только последний kit-архив + `profiles\client4.zip`; сброс прокси 7890; `kept`/`left` лог |
| Telegram | владелец live 401: SOCKS5 `127.0.0.1:7890` → VPS WG (11 Telegram `IP-CIDR`); клиенты 390: `RULE-SET,telegram,WARP` → WARP; `Telegram-Proxy.cmd`; fallback `127.0.0.1:1443` (владелец); MTProto — legacy/DPI |
| Правила | nskgortrans.ru, VK video (12 доменов), splav.ru, technoavia.ru → DIRECT; rutracker sites → VPS; torrents/peers → WARP |

## 2. Тестовый ПК

`DESKTOP-S89JN73`, Windows 10 LTSC 19044, Celeron G540 (**без AVX2**),
кит в `C:\kiberkit`, профиль `client4` (WG 10.8.2.4).

Последний отчёт: 29.11 11:50 (applog 3.10.71), lease `client4` 29.11;
по журналу ожидается **3.10.73 / 377**, подтвердить при включении.
Служба Running, ядро v1, 7890, трей, UAC при загрузке нет.

Цель: **3.10.86 + `client4.zip` 394**; затем nskgortrans/карта и VK Video
напрямую, Telegram клиента — WARP, `.cmd` в ките.

Песочница 3.12 (проверено): kit 3.10.77 + `client4.zip` (252 594 B,
sha `A891FD…B1B2`) → `client4`, 390 правил, 0 `IP-CIDR`,
`RULE-SET,telegram,WARP`, `Start-All -DryRun` OK.
Важно: старую папку `configs\client4` убрать **из** `configs` (например,
в `C:\kiberkit\client4-377`): при любой папке с `profiles` zip не распакуется.

История: 3.10.64 удалил профиль/архивы и оставил прокси (баг `$Keep/$keep`);
исправлено 3.10.65–68; 3.10.72 — профиль `client4.zip`, `settings.json` вне
архива; 3.10.73 — Telegram SOCKS5; 3.10.74 — VK/VPS-эксперимент; 3.10.75 —
владелец VPS/клиенты WARP; 3.10.76 — nskgortrans DIRECT; 3.10.77 — VK DIRECT.

### SAMDESK (без профиля, 3.12)

Кит `D:\торты\kiberkit`, 3.10.78, режим WARP-only. Support 15:50: UAC был
**один раз** при установке службы (`22:41 service=missing`), позже служба
Running, ключ 64. Повторялось окно Windows «Открыть файл» для
`bin\LaunchApp.vbs` (Mark-of-the-Web). В 3.10.80 Start-All снимает
`Zone.Identifier` со скриптов, а предупреждение «без профиля» показывается
один раз (`bin\noprofile-ack.txt`).

## 3. Правила (3.12)

- base 394; клиентские профили 394; live владельца 408 (YouTube VPS override;
  база live 392 + 11 Telegram + 5 YouTube VPS).
  Прежние «425» — подсчёт всех строк-списков YAML (прокси/группы), не правил.
- `play.google.com` → `ChatGPT-Швеция` (VPS): напрямую TLS рвётся/таймаут,
  с VPS 200 за 0,17 с; остальные Google-хосты остаются DIRECT.
- `hdd.by` → DIRECT (3.10.80): без правила шёл через WARP 2,6 с, напрямую
  1,19 с, через VPS 1,09 с; с правилом 0,84 с.
- Telegram: у владельца 11 `IP-CIDR` → `ChatGPT-Швеция` (VPS WG); у клиентов
  IP-правил нет; `RULE-SET,telegram,WARP` и `MATCH,WARP` → WARP.
- `nskgortrans.ru` (3.10.76), VK video: `vkvideo.ru/.com`, `vk.com`, `vk.ru`,
  `vk.me`, `vk.cc`, `userapi.com`, `vk-cdn.net`, `vkuservideo.net`,
  `mycdn.me`, `okcdn.ru`, `cdnvideo.ru` (3.10.77) → DIRECT.
- `splav.ru`, `technoavia.ru` → DIRECT; сайты `rutracker.org/.net`,
  `filmitorrent.net` → VPS; `RULE-SET,torrent,WARP` после сайтовых; пиры/DHT
  по `MATCH,WARP` — VPS не участвует.
- Источник — `rules\base.yaml`; сборка/промоут; live — `add_live_rule.py`.
- VK-страница может отдавать 302 на `login.vk.ru` — нормально; в браузере
  с сессией VK видео и CDN идут напрямую.
- Ozon (3.12): `www/api/ws/seller/finance`, CDN `ozone.ru`/`ozonusercontent.com`
  → DIRECT (ядро 185.73.x), WARP не участвует. Первый ответ `www.ozon.ru`
  ~2,9 с, повторно 0,22 с (kit) / 0,24 с (direct) — anti-bot Озона, не кит.
  VPS: 2,27 с, но `api` 000, `ws` 403 — маршрут на VPS не меняли.
- YouTube (04.12): раньше страница/API шли через VPS, видео — WARP; выравнивание
  на WARP дало 15–20 мин нормы, затем снова просадки (WARP — MASQUE/UDP к
  `162.159.198.2`, 6 портов; похоже на троттлинг UDP).
- **Владелец:** весь YouTube через VPS — `youtube.com`, `youtubei`,
  `googlevideo`, `ytimg`, `ggpht`, `youtube-nocookie`; live 408, стабильно
  (проверено пользователем). **Клиенты 3.10.81:** base 394, `youtube.com` и
  `youtubei.googleapis.com` → WARP, видео уже WARP — весь YouTube на одном IP.
- client5 (3.12, кит 3.10.78): отчёт по статье `dzen.ru/a/...` — target 500/502 мс,
  `www.dzen.ru` 800/729, `zen.yandex.ru` 794/721, но `passport.yandex.ru`
  1753/973, `yastatic.net` 1414/788, `sso.dzen.ru` 1021/278 (kit/direct).
  Все ответы 200/404/410, вердикты `ok`; WARP нет. Похоже на холодный DNS
  ядра/DoH: кит добавляет ~0,6–0,8 с только на незакэшированных хостах.
  План: повторный отчёт; при повторе — `nameserver-policy` для
  `+.dzen.ru`, `+.yandex.ru`, `+.yandex.net`, `+.yastatic.net` → `77.88.8.8`.

## 4. Аренда профиля

- `/opt/kit-leases.json`; ключ `clientN`; поля `machine/host/ts/ip`.
- `machine = SHA256(GUID | COMPUTERNAME | серийник C:)`.
- 409 — занят; 401/403 — отозван; оба → WARP-фолбэк.
- Перенос: `python tools\clients.py unbind --slot N --apply`.
- Запрет: `python tools\clients.py revoke --slot N --apply`.
- Обход: `bin\allow-shared.txt` на ПК.

## 5. Ближайшие шаги

1. Тестовый ПК (офлайн): обновить до 3.10.86, заменить `configs\client4`
   на `client4.zip` (394) — см. блок действий; проверить nskgortrans/карту,
   VK Video, Telegram WARP; деинсталлятор (отказ/профиль «Нет»/«Да»).
2. Владелец: live 408 (эксперимент YouTube через VPS). Проверено 3.12: Telegram tcpdump на VPS —
   `10.8.2.1 → 149.154.167.99:443` через wg0; nskgortrans DIRECT
   (`195.211.5.129`), VK (`87.240.132.78`, `userapi.com`) DIRECT;
   `play.google.com` через кит 200 за 0,91 с (напрямую таймаут);
   `hdd.by` DIRECT 0,84 с.
   Осталось: VK Video в браузере с сессией VK.
3. Диагностика клиента: `Check-Site.cmd` (3.10.78) — URL из буфера,
   авто-разбор поддоменов/зависимостей, отчёт `kind=resource` с временем
   и DNS. Отчёт client5 получен: dzen target 500/502 мс, `passport.yandex.ru`
   1753/973, `yastatic.net` 1414/788; все `ok`. Нужен второй прогон, чтобы
   отличить холодный DNS от постоянной задержки.
4. GUI — отложено (`docs\PROFILES-GUI-SPEC.md`); деинсталлятор — вариант C.
5. `amnezia-dns` на VPS `unhealthy`; подпись exe (SmartScreen) отложена.
6. VPS MTProto 2443/2053/10443 — legacy/DPI; 1443 — только fallback владельца.

## 6. Команды

```powershell
python tools\verify_kit.py
python tools\verify_binaries.py
python tools\build_profiles.py --write
powershell -File tools\promote_profiles.ps1
powershell -File tools\publish_release.ps1
python tools\add_live_rule.py DOMAIN-SUFFIX,<domain>,DIRECT
python tools\clients.py list|stats|monitor
python tools\clients.py unbind --slot N --apply
python tools\clients.py revoke --slot N --apply
```

Клиенту Telegram: `Telegram-Proxy.cmd` в папке кита → Add SOCKS5
`127.0.0.1:7890`. Владельцу fallback `127.0.0.1:1443` через
`tools\TgWsProxy-ViaKit.bat`.

Клиенту диагностика: скопировать адрес страницы в браузере (Ctrl+C),
запустить `Check-Site.cmd`; URL берётся из буфера, отчёт уходит сам.
Если отчёт не ушёл: `bin\reports\report-*.json` передать владельцу.

## 7. Грабли

- `.ps1` только ASCII, русский — в `bin\*.txt` (UTF-8); `.bat` только CRLF.
- `Check-Site.cmd`: URL из `Get-Clipboard`; fallback — InputBox. Ввод домена
  вручную не требуется. Зависимости с 4xx на корне (`404/410`) — `ok`,
  это не ошибка маршрута; `antibot` ставится только целевому URL.
- `analyzer` отчёт обязан иметь `schema=1` (проверка `/api/report`);
  `kind=resource/analyzer` — свободное поле.
- `kiberkit\KiberportalX` и `configs` — gitignore; бинарники только в архивах.
- Сайт хранит 3 версии; больше не расширять.
- `update.bat` обновляет профиль по токену: `GET /api/profile` из
  `/opt/kit-profiles/<version>/clientN.zip`; профиль заменяется с бэкапом,
  ключи остаются; `profile-version.txt` предотвращает повторную загрузку.
  Старый updater (до 3.10.84) профиль не меняет — новый `Start-All` догоняет
  его через `update-kit -ProfileOnly`.
- `Diagnostics.cmd` удалён из кита; `update-kit` удаляет старый файл у клиента.
- Деинсталлятор: PowerShell не различает `$Keep`/`$keep`; `$vps`/`$Vps` в
  `tg-proxy.ps1`; `settings.json` исключён из kit-архива; cleanup — 20 с;
  после распаковки архива диалог галочек показывается заново.
- Не запускать KiberportalX из elevated-скрипта: только explorer/`Start.cmd`.
- После рестарта кита OpenCode — через `OpenCode-Kiberkit.bat` (иначе нет 7890).
- PS 5.1: TLS 1.0 → явно `Tls12`; прогресс глушить `$ProgressPreference`.
- Первый старт после обновления может один раз попросить UAC (служба).
- `LaunchApp.vbs`: окно «Открыть файл» — Mark-of-the-Web, не UAC. Start-All
  с 3.10.80 снимает `Zone.Identifier`; если осталось — `Unblock-File` или
  снять галочку «Всегда спрашивать».
- Без профиля предупреждение WARP-only показывается один раз
  (`bin\noprofile-ack.txt`); удалить файл — показать снова.
- `update.bat`/`Start.cmd` при работающем ките — только смена профиля.
- `app-log`: `%TEMP%\kx-app-out.log`; `App-log.cmd` — ручной.

## 8. Предпочтения

- Русский, кратко, с числами и фактическими сигналами.
- UAC — блоком **ТРЕБУЕТСЯ ДЕЙСТВИЕ ЧЕЛОВЕКА**.
- Клиент не запускает команды и не присылает файлы: автоотчёты.
- Диагностика ресурса: **никакого длинного ввода**. Клиент копирует URL,
  который плохо открывается (Ctrl+C в браузере), и запускает готовый ярлык:
  URL читается из буфера обмена автоматически. Fallback — вставить URL
  в одно поле (Ctrl+V). Ввод домена/списка/команд вручную — недопустим.
  Analyzer принимает URL целиком и сам разбирает хост, поддомены
  и зависимые ресурсы (SSO, CDN, API).
- Название — **Киберкит**; «VPS» без прилагательных.
- Надёжность важнее скорости: ядро v1, не v3.
