# Telegram: SOCKS5 через ядро кита

Основной рабочий маршрут (29.11.2026): **SOCKS5 127.0.0.1:7890** — mixed-port
ядра кита; дальше `MATCH,WARP`. Скорость проверена, работает.

## Подключение

1. Telegram → Settings → Advanced → Connection type → Add proxy → SOCKS5.
2. Server `127.0.0.1`, port `7890`, без логина/пароля.
3. Или `bin\tg-proxy.ps1 add` — откроет
   `tg://socks?server=127.0.0.1&port=7890`.

## Fallback

На машине владельца оставлен старый `TgWsProxy_windows.exe` → `127.0.0.1:1443`.
Запуск: `tools\TgWsProxy-ViaKit.bat` (выставляет `HTTPS_PROXY=127.0.0.1:7890`
и стартует exe). В Telegram оставить `127.0.0.1:1443` как резервный; основной —
SOCKS5.

## Legacy MTProto (не использовать)

VPS `mtprotoproxy` на 2443/2053/10443 + fake-TLS `www.microsoft.com`.
VPS до Telegram достаёт (`core.telegram.org` 200, DC 443), но MTProto-handshake
с RU-сетей режется DPI на высоких портах: Telegram показывает «соединение…»,
прокси недоступен.

`clientN\mtproto.txt` и `tools\provision_tg_secrets.py` — legacy. Сервисы на
VPS не останавливал; при необходимости:

```
systemctl disable --now mtprotoproxy mtprotoproxy-2053 mtprotoproxy-10443
```

## Проверка

`bin\tg-proxy.ps1 status` — покажет, слушает ли ядро 7890, 1443 и какой прокси
использует Telegram. В Telegram должны остаться только SOCKS5
`127.0.0.1:7890` и fallback `127.0.0.1:1443`; три `46.226.165.226:*` — убрать.
