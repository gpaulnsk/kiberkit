# HANDOFF — КИБЕРПОРТАЛ // X (кит)

Дата: 29.11.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git `main`, hub
`kiberportal/main`). Кит: **3.10.77**, сайт `https://kiberkit.duckdns.org`.
Журнал — `PROGRESS.md`; рецепт бинарников — `docs\BUILDS.md`; клиентская
инструкция — `docs\CLIENT-GUIDE-RU.md`.

## 1. Что работает

| Компонент | Состояние |
|---|---|
| Кит | 3.10.77, 390 правил (клиенты), архив 3.10.76/75/74 |
| Запуск | `Start.cmd` → `bin\Start-All.ps1`; автозапуск по галочке (после обновления диалог один раз); UAC только если службу надо чинить; ждёт службу до 40 с; приложение в трее (`silentLaunch`) |
| Обновление | `update.bat` (UAC): сайт → sha256 → бэкап → замена (configs сохраняются) → Start.cmd; прокси обходится |
| Служба | `KiberportalXHelperService`, env `HELPER_AUTH_KEY/SERVICE_NAME/PIPE_NAME` пишет Ensure-Service |
| Ядро | v1 (GOAMD64=v1) из `appshubcc/Bettbox@714130a`, helper пропатчен на его хеш, `app.so` — тот же хеш; `tools\verify_binaries.py` PASS |
| Аренда | `/api/lease`; TTL 15 мин, heartbeat 5 мин, release при выходе; 409/401 → WARP-фолбэк |
| Отчёты | `kind=start` раз в версию, `kind=applog` через 25 с, `kind=support` при сбое; лимит 30/час |
| Деинсталлятор | этапы `[1/9]…[9/9]`, два GUI-окна (удаление / профиль), kit-архив `Киберкит-<version>-<time>.zip` без старых zip/`profiles`/`settings.json`, cleanup оставляет только последний kit-архив + `profiles\client4.zip` (`client4\profiles\<id>.yaml`), сбрасывает системный прокси `127.0.0.1:7890`; после распаковки архива Start снова показывает диалог галочек; cleanup-лог с `kept`/`left` |
| Telegram | владелец live 412: SOCKS5 `127.0.0.1:7890` → VPS WG (11 Telegram `IP-CIDR`); клиенты 377: SOCKS5 → WARP; `Telegram-Proxy.cmd`; fallback `127.0.0.1:1443` (владелец); MTProto — legacy/DPI |

## 2. Тестовый ПК

`DESKTOP-S89JN73`, Windows 10 LTSC 19044, Celeron G540 (**без AVX2**),
кит в `C:\kiberkit`, профиль `client4` (WG 10.8.2.4).

Факты до удаления: служба Running, ядро v1 работает, порт 7890 открыт,
приложение в трее, lease `client4`, handshake идёт.
На 3.10.59 старт после перезагрузки без UAC подтверждён.
29.11 кит обновлён до 3.10.62, затем деинсталлятор 3.10.64 удалил всё,
включая профиль и архивы (баг `$Keep/$keep`), и оставил системный прокси
`127.0.0.1:7890` — браузер без интернета. Позже на 3.10.67 после удаления
остались два zip, папка `kit` (вторая распакованная копия) и `profiles`
с лишней папкой `1791922948349`; 3.10.72 пакует профиль в
`profiles\client4.zip`, kit-архив без старых zip/`profiles`/`settings.json`
(~82 МБ), cleanup оставляет только последний kit-архив + профиль; старые
159/319/82 МБ можно удалить. `kit` — cleanup удалит.
Восстановление: снять прокси
(`inetcpl.cpl` → Подключения → Настройка сети), профиль взять из
`%TEMP%\kiberkit-backups\before-*` (`configs\client4`) или `client4.zip`
(390, без Telegram IP, с nskgortrans/VK);
поставить 3.10.77 + новый `client4.zip` (390).
Telegram клиента: kit 3.10.77 → Start → `Telegram-Proxy.cmd` → SOCKS5
`127.0.0.1:7890` → WARP (VPS не грузится). У владельца live 425 → VPS;
fallback `127.0.0.1:1443` — владельцу; три MTProto убрать.

UAC при загрузке (3.10.56): причина — `autoLaunch=true` в упакованных prefs
(приложение на старте зовёт `schtasks` → UAC) и строгая проверка env
helper. Теперь prefs принудительно `autoLaunch=false`, `silentLaunch=true`,
служба ставится в `start= auto`, задачи «КИБЕРПОРТАЛ // X» удаляются,
`Start-All` ждёт службу до 40 с. Для диагностики — `bin\uac-last.txt`
и поля `admin/helper_ready/uac_last/prefs_auto` в отчётах.

Автозапуск (3.10.64): HKCU Run ставится только если галочка «Добавить в
автозапуск» включена; снятая галочка удаляет ключ, консоль пишет
«Автозапуск: выключен». После обновления диалог показывается один раз
(`settings.version`), чтобы выбор не потерялся; задачи приложения
удаляются при выключенном автозапуске.

UAC (3.10.59): `Test-HelperReady` не смотрит на возраст helper и принимает
любой непустой ключ; формат 64-hex больше не требуется. `app-launch` перед
стартом ставит `autoLaunch=false`, чтобы приложение не звало `schtasks`.
В applog есть `uac_last`, `service`, `prefs_auto`, `helper_key_len`.
Подтверждено на тестовом ПК 25.11: перезагрузка без UAC.

## 3. Правила (29.11)

- `splav.ru` и `technoavia.ru` → **DIRECT** (DDoS-Guard/медленный WARP).
  При правке обнаружен невалидный YAML в `base.yaml` и живом профиле
  (потерянные отступы у трёх правил) — исправлено, 377 правил.
- Сайт трекера `rutracker.org`/`rutracker.net`, `filmitorrent.net` — на
  **VPS** (ChatGPT-Швеция), как и было задумано.
- `RULE-SET,torrent,WARP` стоит **после** сайтовых правил; закачки (пиры,
  DHT) идут по `MATCH,WARP` — VPS в них не участвует.
- Источник правил — `rules\base.yaml`; сборка `python tools\build_profiles.py
  --write`, применение `tools\promote_profiles.ps1`.

## 4. Аренда профиля

- `/opt/kit-leases.json`, ключ — `clientN`, поля `machine/host/ts/ip`.
- `machine = SHA256(GUID | COMPUTERNAME | серийник C:)` — копия папки кита
  не обходит защиту.
- 409 — занят другой машиной; 401/403 — профиль отозван. Оба случая теперь
  дают **WARP-фолбэк**, а не отказ.
- Перенос: `python tools\clients.py unbind --slot N --apply`.
- Запрет: `python tools\clients.py revoke --slot N --apply` (токен убирается,
  lease отвечает 401).
- Обход: `bin\allow-shared.txt` на конкретном ПК.

## 5. Ближайшие шаги

1. На тестовом ПК снять системный прокси (`inetcpl.cpl` → Подключения →
   Настройка сети → «Использовать прокси-сервер» выкл), иначе интернета нет.
2. Восстановить профиль из `%TEMP%\kiberkit-backups\before-*` (`configs\client4`)
   или из `client4.zip`; поставить **3.10.77 + `client4.zip` (390)**.
3. Тест 3.10.77: отказ (ничего не удалено); согласие, профиль «Нет» →
   только последний kit-архив (~82 МБ) + `profiles\client4.zip`; «Да» →
   только последний kit-архив; после удаления прокси сброшен, браузер
   работает. После распаковки архива Start снова показывает диалог
   автозапуска/ярлыков (`settings.json` не в архиве).
4. Старые 159/319/82 МБ можно удалить; проверить `%TEMP%\kiberkit-cleanup.log`
   (`kept=`/`left=`); папка `kit` не должна оставаться. GUI — отложено;
   `docs\PROFILES-GUI-SPEC.md`.
5. Telegram: клиенты 390 → `Telegram-Proxy.cmd` → SOCKS5 `127.0.0.1:7890`
   → WARP; владелец live 425 → SOCKS5 → VPS WG. Fallback `127.0.0.1:1443`
   — владельцу; три VPS MTProto убрать; `mtprotoproxy` — legacy.
6. nskgortrans.ru — DIRECT (3.10.76); проверить карту и расписание.
7. VK Video — DIRECT (3.10.77): `vkvideo.ru`, `vk.com`, `vk.ru`, `userapi.com`,
   `vk-cdn.net`, `vkuservideo.net`, `mycdn.me`, `okcdn.ru`, `cdnvideo.ru`.
   Страница может отдавать 302 на `login.vk.ru` — это нормально, в браузере
   с сессией VK видео играет; CDN идёт напрямую.
8. `amnezia-dns` на VPS `unhealthy`; подпись exe (SmartScreen) отложена.

## 6. Команды

```powershell
python tools\verify_kit.py
python tools\verify_binaries.py
python tools\build_profiles.py --write
powershell -File tools\promote_profiles.ps1
powershell -File tools\publish_release.ps1
python tools\clients.py list|stats|monitor
python tools\clients.py unbind --slot N --apply
python tools\clients.py revoke --slot N --apply
```

## 7. Грабли

- `.ps1` только ASCII, русский — в `bin\*.txt` (UTF-8) через `ru-lib`/`msg`.
- `.bat` только CRLF; `write`-тул пишет LF — конвертировать.
- `kiberkit\KiberportalX` и `configs` — gitignore; бинарники только в архивах.
- Сайт хранит 3 версии; больше не расширять (решение владельца).
- `Invoke-WebRequest` в PS 5.1: TLS 1.0 по умолчанию → явно `Tls12`,
  прогресс глушить `$ProgressPreference='SilentlyContinue'`.
- Первый старт после обновления может один раз попросить UAC (перезапуск
  службы); дальше — без UAC.
- `update.bat`/`Start.cmd` при уже работающем ките ничего не делают, кроме
  смены профиля (3.10.46 сравнивает SHA256 и перезапускает).
- `app-log`: файл лога в `%TEMP%\kx-app-out.log`; `App-log.cmd` — ручной.

## 8. Предпочтения

- Русский, кратко, с числами и фактическими сигналами.
- UAC-действия — блоком **ТРЕБУЕТСЯ ДЕЙСТВИЕ ЧЕЛОВЕКА**.
- Клиент не запускает команды и не присылает файлы: всё автоотчётом.
- Название — **Киберкит**; «VPS» без прилагательных.
- Надёжность важнее скорости: ядро v1, не v3.
