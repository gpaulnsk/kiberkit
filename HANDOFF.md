# HANDOFF — КИБЕРПОРТАЛ // X (кит)

Дата: 25.11.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git `main`, hub
`kiberportal/main`). Кит: **3.10.59**, сайт `https://kiberkit.duckdns.org`.
Журнал — `PROGRESS.md`; рецепт бинарников — `docs\BUILDS.md`; клиентская
инструкция — `docs\CLIENT-GUIDE-RU.md`.

## 1. Что работает

| Компонент | Состояние |
|---|---|
| Кит | 3.10.59, 372 уникальных правила (base 375), архив 3.10.58/57/56 |
| Запуск | `Start.cmd` → `bin\Start-All.ps1`; HKCU Run `Kiberkit` ставится всегда; UAC только если службу надо чинить; ждёт службу до 40 с; приложение в трее (`silentLaunch`) |
| Обновление | `update.bat` (UAC): сайт → sha256 → бэкап → замена (configs сохраняются) → Start.cmd; прокси обходится |
| Служба | `KiberportalXHelperService`, env `HELPER_AUTH_KEY/SERVICE_NAME/PIPE_NAME` пишет Ensure-Service |
| Ядро | v1 (GOAMD64=v1) из `appshubcc/Bettbox@714130a`, helper пропатчен на его хеш, `app.so` — тот же хеш; `tools\verify_binaries.py` PASS |
| Аренда | `/api/lease`; TTL 15 мин, heartbeat 5 мин, release при выходе; 409/401 → WARP-фолбэк |
| Отчёты | `kind=start` раз в версию, `kind=applog` через 25 с, `kind=support` при сбое; лимит 30/час |
| Деинсталлятор | один вопрос про профиль; AppData чистится (обход `-KeepSettings`) |

## 2. Тестовый ПК

`DESKTOP-S89JN73`, Windows 10 LTSC 19044, Celeron G540 (**без AVX2**),
кит в `C:\kiberkit`, профиль `client4` (WG 10.8.2.4).

Факты: служба Running, ядро v1 работает, порт 7890 открыт, приложение
в трее, lease `client4` на этом ПК, handshake идёт.
На ПК стоит **3.10.58**: автозапуск и prefs в порядке, но при загрузке
`helper_ready=False` при `service=Running` — ключ в реестре не в формате
64 lowercase hex. 3.10.59 принимает любой непустой ключ.

UAC при загрузке (3.10.56): причина — `autoLaunch=true` в упакованных prefs
(приложение на старте зовёт `schtasks` → UAC) и строгая проверка env
helper. Теперь prefs принудительно `autoLaunch=false`, `silentLaunch=true`,
служба ставится в `start= auto`, задачи «КИБЕРПОРТАЛ // X» удаляются,
`Start-All` ждёт службу до 40 с. Для диагностики — `bin\uac-last.txt`
и поля `admin/helper_ready/uac_last/prefs_auto` в отчётах.

Автозапуск (3.10.57): `Start-All` при каждом запуске ставит/чинит HKCU Run
`Kiberkit`; задачи приложения удаляются только если этот ключ уже есть.
Поэтому после перезагрузки кит стартует сам, даже если автозапуск в
настройках был выключен.

UAC (3.10.59): `Test-HelperReady` не смотрит на возраст helper и принимает
любой непустой ключ; формат 64-hex больше не требуется. `app-launch` перед
стартом ставит `autoLaunch=false`, чтобы приложение не звало `schtasks`.
В applog есть `uac_last`, `service`, `prefs_auto`, `helper_key_len`.

## 3. Правила (25.11)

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

1. Обновить тестовый ПК до **3.10.59** (запустить `Start.cmd`, один UAC на
   апдейтер), перезагрузить. Проверить: кит стартует сам и **без UAC**.
   Если UAC остался — в свежем applog посмотреть `uac_last`, `service`,
   `helper_key_len` (кто просит и есть ли ключ в реестре).
2. GUI управления профилями — отложено решением владельца; спецификация
   лежит в `docs\PROFILES-GUI-SPEC.md` (P1 read-only, P2 unbind/revoke).
3. Деинсталлятор: выбран вариант **C** — три варианта («удалить всё» по
   умолчанию / сохранить профиль файлом на Рабочий стол / отмена),
   AppData всегда чистится. Реализация отложена.
4. `amnezia-dns` на VPS `unhealthy` (на Clash не влияет); подпись exe
   (SmartScreen) отложена.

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
