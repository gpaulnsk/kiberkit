# Киберкит Сервер — control plane v2

Сервис на Python stdlib, без внешних зависимостей. Слушает только
`127.0.0.1:8098`; публичные клиентские пути проксирует Caddy, админские
доступны только через SSH/loopback.

## Файлы на VPS

```text
/opt/kiberkit-control/kk_control.py
/opt/kiberkit-control/config.json
/opt/kiberkit-control/profile.template.yaml
/opt/kiberkit-control/admin.token   (600, генерируется на VPS)
/opt/kiberkit-control/control.db
/etc/systemd/system/kit-control.service
```

`config.json` заполняется из `config.example.json`; `server_public_key` —
публичный ключ интерфейса wg0 (не приватный).

## Caddy

Публичные пути:

```caddyfile
handle /api/v2/request* { reverse_proxy 127.0.0.1:8098 }
handle /api/v2/state    { reverse_proxy 127.0.0.1:8098 }
handle /api/v2/report   { reverse_proxy 127.0.0.1:8098 }
```

Админские `/api/v2/admin/*` требуют заголовок `X-Admin-Token` (файл
`admin.token` на VPS) и проксируются Caddy по HTTPS для «Киберкит Админ»
(Windows — через SSH/`kkctl.py`, Android — через `AdminApiClient`).
Старый `reverse_proxy /api/* 127.0.0.1:8099` остаётся для старых endpoint'ов,
пока старые клиенты ещё используются.

Слоты: `allowed_slots` = 1–100, `reserved_slots` = 1–5, 25, 26
зарезервированы для админа/тестовых нужд и пропускаются при автоматической
выдаче; новые клиенты и перевыпуск/замена старых профилей автоматически
получают первый свободный слот из 6–100 по порядку вне админского диапазона
(25/26 заняты устройствами владельца; проверено — новая заявка получает 23).
Слот 2 — адрес сервера `10.8.2.2`,
вручную он не выдаётся. `GET /api/v2/admin/clients` добавляет в список
зарезервированные слоты без активного клиента со статусом `занято`, чтобы
Киберкит Админ показывала их как занятые.

Временное автоодобрение заявок: `auto_approve_until` в `config.json`
(ISO-время с зоной, например `2026-12-15T23:59:59+07:00`). Пока время не
истекло, `POST /api/v2/request` сразу одобряет заявку (слот выдаётся
автоматически, пир добавляется в `wg0`), после срока — обычное ожидание
админа. `GET /api/v2/admin/status` возвращает состояние сервера и флаг
автоодобрения.

## Развёртывание и обновление

`server/deploy_vps.sh [install|update|auto]` разворачивает/обновляет control plane:
проверяет/ставит зависимости (python3, docker.io, caddy из apt), копирует файлы и
unit, сохраняет `config.json`/`control.db`/`admin.token`, объединяет правила
нового шаблона с пользовательскими (`merge_template.py`), настраивает Caddy на
`/api/v2/*`, перезапускает `kit-control` и проверяет health-check. Переменные:
`KK_DIR` (по умолчанию `/opt/kiberkit-control`), `KK_PUBLIC_URL`,
`KK_ENDPOINT_HOST`, `KK_SERVER_PUBLIC_KEY`, `KK_AWG_DIR` (по умолчанию
`/opt/amnezia`), `KK_AWG_INSTALL=0` (отключить автоустановку AmneziaWG),
`KK_WARP_PRIVATE_KEY`/`KK_WARP_PUBLIC_KEY` — MASQUE-ключи WARP для генерации
профилей (без них WARP-прокси в профиле не подставится; health-check работает).

На чистом Ubuntu/Debian VPS `install` сам ставит контейнер `amnezia-wg`:
собирает образ из закреплённого `amneziavpn/amneziawg-go` (`server/amnezia/`),
генерирует `wg0.conf` с тем же набором obfuscation-параметров, что в шаблоне
клиента, запускает контейнер (host network, NET_ADMIN, `/dev/net/tun`),
включает `net.ipv4.ip_forward` и iptables NAT/FORWARD. Если в `KK_PUBLIC_URL`
схема `http://` (тест по IP), Caddy создаётся как HTTP-site; для домена —
обычный HTTPS. `update` существующий контейнер и его `wg0.conf` не трогает.

**Self-signed TLS по IP (managed TLS):** если `KK_PUBLIC_URL` — `https://<IP>`
без домена (или `KK_TLS_MODE` не `plain-http`), `tls_manager.py deploy` выпускает
самоподписанный сертификат на 100 лет с IP SAN, хранит поколения в
`tls/state.json` и запускает каждое активное поколение отдельным systemd-юнитом
`kk-caddy-gen<id>.service` на своём порту (с 8443; системный `caddy.service`
отключается). Клиенты закрепляют SHA-256 сертификата (`cert-pin.txt`,
`PinnedHttp`); ротация — `kkctl.py tls-rotate` или кнопка в админке, старые
поколения живут пока на них есть активные клиенты и удаляются автоматически
после их checkin на новом поколении. Подробности — `docs/SELF-SIGNED-TLS.md`.
Для домена (`https://host`) managed-режим не включается: работает обычный
сертификат Caddy/ACME, а `patch_caddy.py` добавляет маршруты `/api/v2/info`,
`/api/v2/client/*`, `/join*`.

В Windows-админке: «Серверы → ПРОВЕРИТЬ SSH / УСТАНОВИТЬ / ОБНОВИТЬ СЕРВЕР»
(пакет берётся из `/updates/server/latest.json`, проверяется SHA-256; обновление
с бэкапом и откатом). Там же — реестр нескольких серверов и перенос клиента
между ними (`export`/`import`, новый профиль и токен сохраняются в
`%APPDATA%\Kiberkit\Admin\transfers\`). В Android-админке — переключение
серверов и перенос по HTTPS API (`control_url` + токен).

## Админский CLI

`kkctl.py` работает только на VPS loopback и читает admin-токен из файла:

```bash
python3 /opt/kiberkit-control/kkctl.py status
python3 /opt/kiberkit-control/kkctl.py requests
python3 /opt/kiberkit-control/kkctl.py clients
python3 /opt/kiberkit-control/kkctl.py reports
python3 /opt/kiberkit-control/kkctl.py report <base64-url> [<base64-json-probes>]
python3 /opt/kiberkit-control/kkctl.py approve <request_id> [slot]
python3 /opt/kiberkit-control/kkctl.py reject <request_id>
python3 /opt/kiberkit-control/kkctl.py reprofile <request_id>
python3 /opt/kiberkit-control/kkctl.py revoke <client_id>
python3 /opt/kiberkit-control/kkctl.py export <client_id>
python3 /opt/kiberkit-control/kkctl.py import <base64-json>
python3 /opt/kiberkit-control/kkctl.py tls-status
python3 /opt/kiberkit-control/kkctl.py tls-rotate
python3 /opt/kiberkit-control/kkctl.py auto-approve on|off
```

Публичные точки: `GET /api/v2/info`, `GET /join` (HTML-подключение с QR-ссылкой
`kiberkit://enroll?...`), `POST /api/v2/client/checkin` (Bearer токен устройства;
Caddy добавляет `X-KK-Tls-Gen`), `POST /api/v2/client/profile` (Bearer токен
устройства; тело `{"profile_sha256":"..."}` — возвращает SHA-256 текущего
шаблонного профиля и сам YAML только при изменении). В `/api/v2/admin/status`
есть блок `tls` с поколениями и числом клиентов.

Киберкит Админ вызывает его по SSH; токен не покидает VPS.

## Проверка ссылок

`POST /api/v2/report` с `route=client-link` (токен устройства) и
`POST /api/v2/admin/report` (admin-токен) принимают `url` и необязательные
пробы `direct`/`proxy`/`warp` (HTTP-код, время, ошибка). Сервер сам проверяет
ссылку с VPS и выбирает рабочий маршрут: `DIRECT` → `VPS` → `WARP` →
`CURRENT` (текущий работает) → `UNREACHABLE`. Для `DIRECT`/`VPS`/`WARP`
правило `DOMAIN-SUFFIX,<host>,<DIRECT|ChatGPT-Швеция|WARP>` вносится в
`profile.full.template.yaml` (бэкап `.bak-rule-*`), а отчёт сохраняет
`working_route`, `rule`, `rule_status`, `rule_message`, `server_check` и пробы. Ответ
содержит `route`, `result`, `rule`, `rule_status`, `rule_message`.

## Тест

```bash
# заявка
curl -sS -X POST https://kiberkit.duckdns.org/api/v2/request \
  -H 'Content-Type: application/json' \
  -d '{"name":"canary","machine_id":"test","public_key":"<base64-32>"}'

# админ (только на VPS loopback)
curl -sS http://127.0.0.1:8098/api/v2/admin/requests \
  -H "X-Admin-Token: $(cat /opt/kiberkit-control/admin.token)"

curl -sS -X POST http://127.0.0.1:8098/api/v2/admin/requests/<id>/approve \
  -H "X-Admin-Token: $(cat /opt/kiberkit-control/admin.token)" \
  -H 'Content-Type: application/json' -d '{"slot":98}'
```

Профиль v2 содержит `__KK_LOCAL_KEY__`, а не приватный ключ. Peer добавляется
только при approve; `wg0.conf` перед изменением копируется в
`wg0.conf.bak-v2-*`.
