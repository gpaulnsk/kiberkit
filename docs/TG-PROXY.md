# Telegram: SOCKS5 через ядро кита → VPS

Рабочий маршрут (30.11.2026): **SOCKS5 127.0.0.1:7890** (mixed-port ядра) →
группа `ChatGPT-Швеция` (VPS, WireGuard). В профиль добавлены диапазоны
Telegram IP (`IP-CIDR`/`IP-CIDR6`, `no-resolve`); в профиле 388 правил.

## Клиенту

1. Обновить кит до **3.10.74** (или новее) через `update.bat`.
2. Запустить `Start.cmd`, дождаться значка в трее; порт 7890 должен слушать.
3. В папке кита дважды кликнуть **`Telegram-Proxy.cmd`**
   (то же, что `bin\tg-proxy.ps1 add`).
4. В Telegram нажать **Add** для SOCKS5: server `127.0.0.1`, port `7890`,
   без логина/пароля.
5. Оставить только SOCKS5; MTProto/1443 клиенту не нужны.

Трафик Telegram идёт: Telegram → ядро кита → WireGuard → VPS → Telegram.
Проверка: `bin\tg-proxy.ps1 status` (SOCKS5/1443), на VPS — `wg show` и
трафик слота clientN.

## Fallback (только машина владельца)

`TgWsProxy_windows.exe` → `127.0.0.1:1443`, запуск
`tools\TgWsProxy-ViaKit.bat` (ставит `HTTPS_PROXY=127.0.0.1:7890`).
В Telegram оставлен как резервный; клиентам не нужен.

## Legacy MTProto (не использовать)

VPS `mtprotoproxy` на 2443/2053/10443 + fake-TLS: VPS до Telegram достаёт,
но handshake с RU-сетей режется DPI на высоких портах.
`clientN\mtproto.txt` и `tools\provision_tg_secrets.py` — legacy.

## Проверка

`bin\tg-proxy.ps1 status` — слушает ли 7890/1443 и какой прокси использует
Telegram. В Telegram должны остаться SOCKS5 `127.0.0.1:7890` (основной) и,
на машине владельца, fallback `127.0.0.1:1443`; три `46.226.165.226:*` — убрать.
