# Telegram: владелец — через VPS, клиенты — через WARP

Разделение (30.11.2026):

- **Владелец** (live-профиль, слот 1): 412 правил, 11 `IP-CIDR`/`IP-CIDR6`
  Telegram → `ChatGPT-Швеция` (VPS, WireGuard). Telegram через SOCKS5
  `127.0.0.1:7890` → VPS.
- **Клиенты** (`client3..22`): 377 правил, Telegram IP-правил нет; SOCKS5
  `127.0.0.1:7890` → `MATCH,WARP` → WARP. VPS не нагружается.
- Кит **3.10.75**; клиентский профиль 377; `Telegram-Proxy.cmd` (SOCKS5).

## Клиенту

1. Кит 3.10.75 + профиль `clientN.zip` (377, без Telegram IP).
2. `Start.cmd`; трей; порт 7890.
3. `Telegram-Proxy.cmd`; в Telegram Add SOCKS5 `127.0.0.1:7890`.
4. Трафик Telegram идёт через WARP; VPS — только AI/остальное.

## Владельцу

Live-профиль уже содержит 11 Telegram IP → VPS; применён через `Nails-apply`.
Проверка: на VPS `wg show wg0` — трафик `10.8.2.1` при отправке в Telegram;
`bin\tg-proxy.ps1 status` — SOCKS5.

## Fallback / legacy

- `127.0.0.1:1443` (`TgWsProxy` через `tools\TgWsProxy-ViaKit.bat`) —
  fallback владельца; клиентам не нужен.
- VPS `mtprotoproxy` 2443/2053/10443 — legacy/DPI; не использовать.
- `clientN\mtproto.txt`/`provision_tg_secrets.py` — legacy.

## Проверка

`bin\tg-proxy.ps1 status` — SOCKS5/1443. На VPS `wg show` — трафик слота
клиента при Telegram. Клиенты не должны создавать Telegram-трафик на VPS.
