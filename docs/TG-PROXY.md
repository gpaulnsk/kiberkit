# Telegram: владелец — через VPS, клиенты — через WARP

Актуально для кита **3.10.77** (3.12.2026).

- **Владелец** (live, 401 правило): 11 `IP-CIDR`/`IP-CIDR6` Telegram →
  `ChatGPT-Швеция` (VPS, WireGuard). Telegram → SOCKS5 `127.0.0.1:7890` → VPS.
- **Клиенты** (`client3..22`, 390 правил): Telegram IP-правил нет;
  `RULE-SET,telegram,WARP` → WARP (иначе `MATCH,WARP`). VPS не грузится.
- `Telegram-Proxy.cmd` в ките; `bin\tg-proxy.ps1 add` — то же.

## Клиенту

1. Кит 3.10.77 + `clientN.zip` (390).
2. `Start.cmd`; трей; 7890.
3. `Telegram-Proxy.cmd` → Add SOCKS5 `127.0.0.1:7890` (без логина).
4. Трафик Telegram — WARP; nskgortrans/VK — DIRECT.

## Владельцу

Live 401 уже применён (`Nails-apply`). Проверка: на VPS `wg show wg0` —
трафик `10.8.2.1` при отправке в Telegram; `bin\tg-proxy.ps1 status` — SOCKS5.

## Fallback / legacy

- `127.0.0.1:1443` (`TgWsProxy` через `tools\TgWsProxy-ViaKit.bat`) —
  fallback владельца; клиентам не нужен.
- VPS `mtprotoproxy` 2443/2053/10443 — legacy/DPI.
- `clientN\mtproto.txt`/`provision_tg_secrets.py` — legacy.

## Проверка

`bin\tg-proxy.ps1 status`; на VPS `wg show`; клиенты не должны создавать
Telegram-трафик на VPS.
