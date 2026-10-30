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

## Следующий шаг

- Раздать 20 конфигов (по одному на человека), при выдаче оставлять в
  `configs\` только папку этого клиента.
- При необходимости проверить конкретный WG-слот на чистой машине/в песочнице.
