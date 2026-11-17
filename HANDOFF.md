# HANDOFF — КИБЕРПОРТАЛ // X (новая сессия)

Дата: 18.11.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git, ветка `main`).
Этот файл — первое, что нужно прочитать в новой сессии. Полный журнал —
`PROGRESS.md`, исторический контекст — `SESSION_STATE.md`, правила — `AGENTS.md`.

## 0. ОБНОВЛЕНИЕ 18.11 — киберкит 2.1.0+r372 (полу-переносимая платформа)

- **Версия:** `VERSION` = `2.1.0+r372`, теги в hub:
  `kiberkit-2.0.0-r372-baseline` (до работ) и `kiberkit-2.1.0-r372-portable`.
- **Правила отделены от ключей:** `rules\base.yaml` (372 правила, в git) —
  единственный источник; `tools\build_profiles.py` собирает профили в staging
  `build\profiles\`; живые конфиги меняет только `tools\promote_profiles.ps1`
  (бэкап → проверка → пересборка раздачи → при сбое автo-откат).
  Ручной откат — `tools\rollback_profiles.ps1`.
- **Полевой комплект:** `tools\field\make_field_kit.ps1 -Client N -Out E:\kiber-field`
  → 146 МБ (проект на ветке `field/clientN-<дата>`, кит с ОДНИМ профилем, правила,
  скрипты). В поле: `field.ps1` (admin) → правка `rules\base.yaml` →
  `build_profiles.py --write` → `promote_profiles.ps1`; `collect.ps1` пишет
  `reports\field-<host>-<дата>.zip`; `bring_back.ps1` коммитит ветку и пушит в
  исходный репозиторий (или `-Offline` → `patches\*.patch`), `-Clean` чистит флешку.
  Инструкция — `docs\FIELD-CYCLE.md`, план и будущие версии — `docs\PORTABLE-FIELD-PLAN.md`.
- **Проверки 18.11:** `python tools\verify_kit.py` = PASS 20/20 (372 правила),
  `python tools\build_profiles.py --verify` = 20 built, 0 problems,
  promote/rollback прогнаны (PASS + автo-откат), комплект собран (146.3 МБ),
  collect → zip 6 КБ, офлайн-патч 550 Б.
- **Telegram:** свой MTProto-прокси на VPS, порты **2443 / 2053 / 10443**
  (fake-TLS `www.microsoft.com`, `PREFER_IPV6=False`, `USE_MIDDLE_PROXY=True`),
  в Telegram включено автопереключение (идёт по кругу, по порядку списка).
  Документация — `docs\TG-PROXY.md`; статус/переключение —
  `tools\tg-proxy\tg-proxy.ps1 status|vps|ws`.
- **Раздача:** `kiberkit-client-distr\kiberkit-distr\kiberkit-<дата>.zip` +
  `client-profiles\clientN.zip` (20 шт.), 72.4 МБ.

## 0.0 ОБНОВЛЕНИЕ 15.11 — rutracker.org через VPS

- Правило `DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция` нанесено в 22 профиля
  (20 kit + owner + установленный), бэкапы `settings-backup-3110\rutracker-pre-patch\`.
- VPS отдаёт `rutracker.org/forum/index.php` = **200** (96.5 КБ, 1.04 с);
  с домашнего маршрута — 502. Живая проверка через 7890: rutracker/dzen/opencode = 200.
- `dist` пересобран (59 правил, 20 zip), `verify_kit.py` = PASS 20/20.
- Применение: `Rutracker-apply.bat` (GUI стартует **без** прав админа; повтор с
  перезапуском, если проверки не дали 200) → лог `C:\Temp\kiberportal-switch\rutracker.txt`.
- Харнесс: план `docs\ai\harness\plans\rutracker-vps` — approve (unbound), gate ok=1,
  6/6 done. ⚠ В 1.6 approve с `--preflight` непроходим (хеш плана считается после
  смены статусов) — использовать unbound-путь.

## 0.1 ОБНОВЛЕНИЕ 31.10 09:02 — P0 ЗАКРЫТ (PASS)

- **OpenCode работает через кит/VPS**: WARP (`AmneziaWGTunnel$STR.WARP22312`,
  `AmneziaWGManager`) — **Stopped**, Portal WG GUI закрыт; активен
  `KiberportalX` (ядро `KiberportalXCore` + `KiberportalXHelperService`),
  прокси `127.0.0.1:7890` слушает, system proxy = 1, маршрут до VPS — `Ethernet 4`.
- OpenCode перезапущен лаунчером с `HTTPS_PROXY=http://127.0.0.1:7890`;
  факты: 7 established на `127.0.0.1:7890` от процессов OpenCode;
  WG-пир слота 1 на VPS — handshake 1м40с, transfer растёт.
- `p0.txt`: `opencode.ai`/`api.opencode.ai`/`models.dev` = 200, CLI models = 30,
  `VERDICT PASS`. Всё запускается одной кнопкой: `P0-run.bat` (UAC).
- Возврат на Portal WG: `tools\rollback_to_portalwg.ps1` (elevated) + открыть
  OpenCode обычным способом (без `HTTPS_PROXY`).
- ⚠ Кириллица в пути ломает `cmd`/`Start-Process` без UAC: bat-обёртки держать
  ASCII, папку искать через PowerShell, не через `for /d` с `!`.

## 1. Текущее состояние (на момент передачи 08:57)

- **Portal WG работал**, активен профиль `STR.WARP22312`; WARP-службы
  `AmneziaWGManager` и `AmneziaWGTunnel$STR.WARP22312` — Running.
- System proxy **выключен** (`ProxyEnable=0`), маршрут до VPS идёт через
  `STR.WARP22312`. Это рабочий путь для OpenCode.
- `KiberportalX` GUI/ядро **не запущены**; работает только
  `KiberportalXHelperService`.
- Последний коммит перед передачей: `4147f82` (fix switch service order).
  Рабочее дерево чистое; hub — `kiberportal/main`.
- Пользователь вручную вернул Portal WG после неудачного switch 08:44.

## 2. Что уже сделано и проверено

### Клиенты и сервер

- **20 WG-клиентов**: слоты 3–22, папки `kiberkit\configs\client3…client22`.
  Все без `preshared-key`, у всех OpenCode-правила.
- **20 Xray-клиентов**: UUID 1–20, `client-configs\client1…client20.yaml`,
  сервер `/opt/xray-reality/`.
- На VPS **21 пир** (слот 1 владельца + 3–22), **0 PSK**, ключи сверены 20/20.
- `provision_clients.py --verify-only` = PASS; Xray E2E xray.exe = 200/204,
  exit IP `46.226.165.226`.
- Бэкапы на VPS: `/opt/amnezia/wg0.conf.bak-*`,
  `/opt/xray-reality/config.json.bak-*`, `clients.txt.bak-*`.

### Kit-профили

- В каждом из 20 профилей: WG `clientN` + Xray `Xray_REALITY_(N-2)` в группе
  `ChatGPT-Швеция` (select, по умолчанию WG). Xray — fallback.
- OpenCode-правила стоят первыми:
  `DOMAIN-SUFFIX,opencode.ai,ChatGPT-Швеция`,
  `DOMAIN-SUFFIX,models.dev,ChatGPT-Швеция`.
- `kiberkit-client-distr\client-profiles\client3…client22.zip` — 20 архивов профилей
  (внутри папка `clientN`), по 0.24 МБ, с `CHECKSUMS.txt`.
  Без PSK, с WG+Xray. `kiberkit-client-distr\` в gitignore. Инструкция — `CLIENT-UPDATE.md`.

### OpenCode: ключевой вывод

- Kit в **system-proxy** режиме OpenCode CLI **не обслуживает**:
  `opencode-cli.exe` ходит на уровне WARP, а не через `127.0.0.1:7890`.
  Переключение на KiberportalX дало `ECONNRESET` и было откатано.
- Но CLI **поддерживает `HTTPS_PROXY`**. Доказано dummy-прокси:
  поймано `CONNECT opencode.ai:443`, а `--standalone models` через прокси
  вернул `opencode-go/*` (gpt-6-luna, claude-haiku-5-5, gemini-4-argon,
  grok-4.7 и др.). Это открывает путь к моделям через VPS.
- Подготовлены:
  - `OpenCode-Kiberkit.bat` — ставит `HTTPS_PROXY/HTTP_PROXY/ALL_PROXY=7890`,
    проверяет порт и перезапускает OpenCode;
  - `tools\test_opencode_proxy.ps1` — `--standalone models` через кит;
  - `tools\switch_to_kiberportal.ps1` — switch с закрытием Portal WG;
  - `tools\rollback_to_portalwg.ps1` — возврат Portal WG.

### Xray fallback

- Узел в профилях есть, YAML валиден, сервер исправен (UFW off, 8443 слушает,
  self-test OK), но с текущего ISP **прямой TCP 8443 и альтернативные
  2053/2083/2087/2096/9443/4443 закрыты**. Через WARP Xray работает.
- Вывод: на этом ISP Xray-fallback не использовать; это не ошибка профиля.
  Позже — 443-мультиплекс или другой хост.

## 3. Что не сработало и почему

1. **Switch 08:22** — Portal WG GUI не был закрыт, он сам вернул WARP и proxy.
   Скрипт теперь закрывает GUI Portal WG.
2. **Switch 08:44** — скрипт останавливал `AmneziaWGManager` первым; менеджер
   удалял туннельную службу, следующий `Stop-Service` падал. Rollback тоже
   пытался стартовать отсутствующую службу. KiberportalX не запускался.
   **Исправлено**: туннель останавливается первым, отсутствие службы терпится;
   rollback стартует менеджер, ждёт 2 с, стартует туннель только если он есть,
   затем Portal WG. Повторно **не проверялось**.
3. **OpenCode + system proxy** — CLI игнорирует WinINET; нужен `HTTPS_PROXY`.
4. **Xray direct** — порты закрыты провайдером; профиль ни при чём.

## 4. План следующей сессии (по порядку)

### P0. Проверить OpenCode через kit + VPS (главное)

1. Убедиться, что пользователь готов к краткому обрыву сессии.
2. Запустить **elevated**:
   ```
   C:\Temp\!OpenCode-Киберпортал\tools\switch_to_kiberportal.ps1
   ```
   Он закроет Portal WG, остановит WARP, поднимет KiberportalX (слот 1),
   проверит `opencode.ai`/`api.opencode.ai` через 7890, включит proxy.
   Ожидаемый лог: `SWITCHED`.
3. Не перезапуская OpenCode, выполнить:
   ```
   powershell -NoProfile -ExecutionPolicy Bypass -File ^
     "C:\Temp\!OpenCode-Киберпортал\tools\test_opencode_proxy.ps1"
   ```
   Ожидается `PASS` и список `opencode-go/*` в `C:\Temp\opencode_models.txt`.
4. Если PASS — запустить `C:\Temp\!OpenCode-Киберпортал\OpenCode-Kiberkit.bat`.
   OpenCode перезапустится с `HTTPS_PROXY=127.0.0.1:7890`; сессия оборвётся.
   После reconnect проверить: модели, ответ агента, `opencode.ai`/`api.opencode.ai`.
5. Если FAIL — **elevated** `tools\rollback_to_portalwg.ps1`, вернуть Portal WG.
6. Не повторять исследование: env-proxy уже доказан, проблема только в
   наследовании env десктопным приложением/CLI.

### P1. Раздать обновления клиентам

- Кому: у кого WG-конфиг выдан **до 18.10** (в yaml есть `preshared-key`).
- Что: `kiberkit-client-distr\client-profiles\clientN.zip` вместо `kiberkit\configs\clientN`.
- Xray 1–10 менять не нужно.
- Инструкция: `CLIENT-UPDATE.md`.

### P2. Xray fallback (отложено)

- На этом ISP прямой TCP закрыт; не тратить время на профиль.
- Варианты: 443-мультиплекс с amnezia-xray, другой хост/транспорт.

### P3. Установленный KiberportalX

- Если пользователь захочет использовать установленный KiberportalX вместо
  Portal WG: профиль уже пропатчен, но нужен рестарт службы/GUI (UAC).
- Для OpenCode всё равно нужен `HTTPS_PROXY`/лаунчер.

## 5. Где что лежит

| Файл/папка | Назначение |
|---|---|
| `PROGRESS.md` | подробный журнал, числа, задачи, дефекты |
| `SESSION_STATE.md` | исторический handoff (много контекста) |
| `AGENTS.md` | правила проекта и статус |
| `CLIENTS.md` | раздача, слоты, Xray, OpenCode |
| `CLIENT-UPDATE.md` | обновление старых PSK-клиентов |
| `kiberkit\configs\client3…22` | 20 профилей WG+Xray (gitignore) |
| `kiberkit-client-distr\` | раздача: `kiberkit-distr\` (программа) + `client-profiles\` (профили), gitignore |
| `client-configs\client1…20.yaml` | Xray-узлы/ссылки (gitignore) |
| `SECRETS.local.md` | приватные ключи (gitignore) |
| `OpenCode-Kiberkit.bat` | запуск OpenCode с HTTPS_PROXY=7890 |
| `tools\switch_to_kiberportal.ps1` | Portal WG → KiberportalX |
| `tools\rollback_to_portalwg.ps1` | возврат Portal WG |
| `tools\test_opencode_proxy.ps1` | проверка CLI через кит |
| `tools\provision_clients.py` | провижининг WG+Xray, `--verify-only` |
| `tools\add_opencode.py` | правила OpenCode в профили |
| `tools\add_xray_to_kit.py` | Xray-узел в 20 профилей |
| `tools\warp_pause_test.ps1` | пауза WARP + host-тест WG |
| `tools\warp_pause_kit.ps1` | пауза WARP + kit E2E |
| `settings-backup-3110\` | бэкапы профилей (gitignore) |
| `sandbox_portal\results\` | логи E2E (gitignore) |

## 6. Проверки и числа (не выдумывать заново)

- `provision_clients.py --verify-only`: 21 пир, 0 PSK, 20/20 ключей, 20 Xray.
- Portal WG E2E client22: handshake 7 s, TCP `10.8.2.2:8443` = True,
  ping 3/3, endpoint `109.174.48.53`; WARP восстановлен.
- Kit HTTP E2E: `opencode.ai`/`api.opencode.ai`/`models.dev` = 200 через 7890,
  exit `46.226.165.226`.
- HTTPS_PROXY dummy: `CONNECT opencode.ai:443`; models `opencode-go/*`.
- Xray direct: 8443/2053/2083/2087/2096/9443/4443 = False с хоста;
  на VPS UFW off, 8443 слушает, self-test OK; через WARP Xray = 200/204.

## 7. Грабли (уже пойманы)

- `.bat` — CRLF; `curl -w` в батнике писать `%%{http_code}`.
- `Start-Process -Wait` может ждать GUI вечно; использовать
  `$p.WaitForExit(ms)`.
- WARP/manager: сначала stop tunnel, потом manager; rollback — manager, wait,
  tunnel only if exists, then Portal WG.
- OpenCode CLI **не** использует system proxy; только `HTTPS_PROXY`/TUN.
- Kit в `configs\` требует РОВНО одну папку; на машине владельца — установленный
  KiberportalX/слот 1, не kit с 20 клиентскими папками.
- Приватные ключи — только в `SECRETS.local.md`/`kiberkit\configs`/`dist`
  (все gitignore); в чат и git не выносить.
- После switch KiberportalX GUI может работать elevated; закрывать через UAC.

## 8. Первые действия в новой сессии

1. Прочитать этот файл, затем `PROGRESS.md`; посмотреть `git log --oneline -6`.
2. Проверить состояние:
   ```
   Get-Service AmneziaWGManager,'AmneziaWGTunnel$STR.WARP22312'
   Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' |
     Select ProxyEnable,ProxyServer
   Find-NetRoute -RemoteIPAddress 46.226.165.226
   ```
3. Спросить пользователя, готов ли он к P0 (switch + restart OpenCode).
4. Не повторять уже сделанное: 20 клиентов, сервер, Xray-блокировка,
   env-proxy — исследованы. Начинать с P0.

## 9. Предпочтения пользователя

- Русский, кратко, по делу; результаты — с числами и фактическими сигналами.
- Если нужно действие (UAC, закрыть/запустить программу, перезапуск сессии) —
  писать заметно: **НУЖНО ОТ ТЕБЯ**.
- При switch/перезапуске OpenCode сессия может оборваться — предупреждать.
- После каждого этапа сохранять в `PROGRESS.md`/git; не терять наработки.
- Компакция — около 300k контекста; состояние должно быть в файлах.
