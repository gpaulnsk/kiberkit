# PROGRESS — КИБЕРПОРТАЛ // X (новая папка проекта)

Обновлено: 31.10.2026.

## Цель

Проект из `C:\Temp\!Test opencode` скопирован в `C:\Temp\!OpenCode-Киберпортал`
(старая папка не изменяется). Задача: расширить раздачу до **20 клиентов**,
внести изменения на VPS и применить их в работе (live-пиры, рестарт Xray).

## Состояние: ВЫПОЛНЕНО, проверки PASS

| Что | Было | Стало |
|-----|------|-------|
| WireGuard (AmneziaWG) клиенты | 9 (слоты 3–11) | **20 (слоты 3–22)** |
| Xray VLESS+REALITY клиенты | 10 (UUID 1–10) | **20 (UUID 1–20)** |
| Пиры на VPS | 11 (1, 3–12) | **21 (1, 3–22)** |
| PSK у пиров | 0 | **0** (все `(none)`) |
| `xray-reality` | 10 UUID | **20 UUID, перезапущен** |

## Что сделано на VPS (46.226.165.226)

1. Бэкапы перед изменениями:
   - `/opt/amnezia/wg0.conf.bak-<timestamp>`
   - `/opt/xray-reality/config.json.bak-<timestamp>`
   - `/opt/xray-reality/clients.txt.bak-<timestamp>`
2. WireGuard: слоты 13–22 созданы через `/opt/add_wg_client.sh` (без PSK),
   применены live через `awg set` — рестарт контейнера не требовался.
   Слот 12 (бывший тестовый) переиспользован как клиент 12 — ключи сохранены.
3. Xray: сгенерированы 10 UUID (11–20), записаны в `config.json` и `clients.txt`,
   проверка `docker exec xray-reality xray -test -c /etc/xray/config.json` = OK,
   затем `docker restart xray-reality`; порт 8443 слушает.
4. Клиентские yaml для Xray перезаписаны и на сервере (`/opt/xray-reality/clients/`).

## Что сделано локально

- `kiberkit\configs\client12 … client22` — новые папки профилей (шаблон client11,
  заменены только `ip:` и `private-key:`); всего 20 папок `client3..client22`.
- `client-configs\client1.yaml … client20.yaml` — перегенерированы, заголовки
  `(of 20)`; у всех валидные `vless://`-ссылки.
- `SECRETS.local.md` — таблица слотов 12–22 (private + public), файл в gitignore.
- `tools\provision_clients.py` — идемпотентный провижининг WG+Xray и проверка.
- `tools\test_xray_client.py` — локальный E2E одного Xray-клиента.
- `CLIENTS.md`, `kiberkit\README.md`, `AGENTS.md` — числа и таблица обновлены.
- `setup_xray.sh` — NCLIENTS=20 + защита от повторного запуска на живой сервер.

## Проверки (фактические)

```
python tools\provision_clients.py --verify-only
  WG peers on server: 21; missing slots: none
  peers with PSK: 0
  key pairs verified: 20/20; mismatched: none
  Xray local configs: 20
  RESULT: PASS

python tools\test_xray_client.py
  https://api.ipify.org            -> 200
  https://www.google.com/generate_204 -> 204
  exit IP: 46.226.165.226
```

- Все 20 профилей WG парсятся YAML-парсером; IP и private-key уникальны,
  публичные ключи сверены с сервером (20/20).
- WireGuard E2E с этой машины не запускался (кит на своей машине запускать
  запрещено — подхватит чужой слот). Серверная часть и пары ключей проверены;
  слот 12 ранее подтверждён в песочнице (handshake без PSK).

## Важные ограничения

- Слот 2 (`10.8.2.2`) — адрес сервера, клиентам НЕ выдаётся.
- Один слот = одно устройство (WireGuard держит один endpoint).
- Приватные ключи — только в `SECRETS.local.md` и папках конфигов (gitignore).
- Старые клиентские конфиги с `preshared-key` не подключатся — выдавать
  обновлённые yaml из `kiberkit\configs\clientN`.

## Git и состояние сессии

- Локальный репозиторий: `C:\Temp\!OpenCode-Киберпортал`, ветка `main`.
- Hub: `C:\Temp\!OpenCode-Git\hub.git`, ветка `kiberportal/main`,
  тег `kiberportal-20clients-20261031`.
- Правило работы: каждые ~300k контекста — компактизация сессии. Перед ней
  обязательно обновить `PROGRESS.md` (что сделано, числа, где остановились,
  следующий шаг) и закоммитить; после компактизации продолжать по `PROGRESS.md`,
  `git log` и `CLIENTS.md`, а не по памяти диалога.
- Секреты и клиентские конфиги в git не попадают: `.gitignore` исключает
  `SECRETS*.md`, `kiberkit/configs/`, `client-configs/`, `sandbox_portal/`,
  `portal_wg/app/`, `*.conf`, `*.exe`, `*.zip`.

## Песочница: проверка Portal WG (31.10, в работе)

Цель: проверить новый WG-слот 22 через реальное приложение **PORTAL WG 3.0.7**
(`portal_wg\PORTAL-WG-Portable_3.0.7_.zip`, внутри `PORTAL WG.exe` + `awg.exe`),
а не только серверные ключи.

Стенд:

- `tools\make_portalwg_conf.py <slot>` — собирает `.conf` из профиля кита
  (AmneziaWG: Jc/Jmin/Jmax/S1–S4/H1–H4, Address /32, DNS 1.1.1.1/8.8.8.8).
- `sandbox_portal\` — `test.wsb`, `run_test.bat`, `run_ab.bat` (артефакты,
  в git не идут). Гостевая шара: `C:\Temp\kiberportal-sandbox` → `C:\SharedHost`.
- Тест: `/installtunnelservice` → `sc query` → `awg show` → curl `api.ipify.org`
  и `generate_204` → `/uninstalltunnelservice` → shutdown песочницы.

Первый прогон (client22, 06:48):

- служба `AmneziaWGTunnel$client22` = RUNNING, интерфейс `client22` поднялся,
  адрес `10.8.2.22`, pubkey `EB+VKwZ2F+…` совпал, параметры Jc/S1–S4 применились;
- **handshake не прошёл**: `transfer: 0 B received, 788 B sent`, оба curl = timeout;
- `installmanagerservice` ругнулся на трей-иконку (не влияет на туннель);
- песочница закрылась через `shutdown`, хост показал «Подключение потеряно
  0x80072746» — это следствие shutdown, не ошибка теста.

Следующий шаг (A/B): в одной песочнице прогнать `client12` (слот, ранее
подтверждённый в песочнице 18.10) и `client22`; одновременно снять `tcpdump`
на VPS (`udp port 51821`). Это разделит три причины: UDP из песочницы,
совместимость Portal WG/AmneziaWG 3.0.5 с сервером, конкретный слот.

### Маршрутизация (важно для теста)

На хосте активен full-tunnel WARP `STR.WARP22312`; `Find-NetRoute` для
`46.226.165.226` показывает интерфейс `STR.WARP22312`. Через WARP TCP 8443
(Xray) работает, но UDP 51821, вероятно, режется. Для чистого теста нужен
временный обход только для IP VPS:

```
# elevated PowerShell
.\tools\vps_route_direct.ps1          # add 46.226.165.226/32 via 192.168.1.1
.\tools\vps_route_direct.ps1 -Remove  # restore full WARP
```

Скрипт трогает только `46.226.165.226/32`, остальной трафик остаётся в WARP.
Запуск — после подтверждения владельца (UAC).

### Результаты 07:15 — host-тест Portal WG 3.0.7

Временный туннель `client22host` на хосте (портативный Portal WG, конфиг
`AllowedIPs = 10.8.2.2/32`), `/32` маршрут до VPS, один UAC:

- служба `AmneziaWGTunnel$client22host` = RUNNING, интерфейс поднялся;
- **handshake прошёл**: клиент `latest handshake: 2 seconds ago`,
  сервер видел `latest handshake` и `transfer: 360 B received, 310 B sent`;
- но endpoint на сервере = `104.28.212.74:58602` — это **WARP exit**, то есть
  UDP-трафик Portal WG всё равно ушёл через WARP, несмотря на `/32` маршрут;
- `ping 10.8.2.2` = 3 отправлено, 0 получено (данные через WARP не проходят);
- очистка прошла: туннель удалён, маршрут снят, службы нет, WARP восстановлен.

Вывод: **Portal WG 3.0.7 совместим с сервером по handshake и ключам**;
остаётся только прямой data-path. WARP перехватывает UDP процесса Portal WG
(WFP/kill-switch), поэтому маршрут `/32` его не выводит. Для чистого E2E нужно
на ~60–90 секунд остановить WARP-туннель (службы `AmneziaWGManager` +
`AmneziaWGTunnel$STR.WARP22312`), прогнать host-тест и поднять их обратно.
Сессия OpenCode на это время может оборваться; скрипт завершит тест и вернёт
WARP в `finally`.

### Результаты 07:00–07:10

- Маршрут `/32` добавлен (Ethernet 4 → 192.168.1.1) и проверен: с хоста TCP до
  VPS идёт напрямую (SSH дошёл, но auth denied — ключ ограничен/не тот source),
  **но песочница при активном маршруте потеряла DNS** (`api.ipify.org` не
  резолвится) и `tracert` вернул `1231` (network unreachable). NAT песочницы
  привязан к WARP-интерфейсу, per-IP маршрут её не выводит. Маршрут снят,
  WARP/SSH восстановлены.
- **VPS-local тест слота 22 (контейнер AmneziaWG, без участия хоста):**
  handshake `4 seconds ago`, ping `10.8.2.2` — **3/3, 0% loss**. Серверный пир,
  ключи и параметры Jc/S1–S4/H1–H4 рабочие.
- Вывод: блокер песочницы — путь через WARP, а не новые клиенты.
- Следующий тест (предложен): временный туннель Portal WG **на хосте** с
  `AllowedIPs = 10.8.2.2/32` (без default route), плюс `/32` маршрут до VPS;
  WARP остаётся включённым, один UAC, автоочистка в `finally`.

## Следующий шаг

- Получить добро на host-тест Portal WG (или паузу WARP для песочницы).
- Довести E2E, зафиксировать результат в `PROGRESS.md` и `SESSION_STATE.md`.
- Раздать 20 конфигов (по одному на человека), при выдаче оставлять в
  `configs\` только папку этого клиента.
- При необходимости проверить конкретный WG-слот на чистой машине/в песочнице.
