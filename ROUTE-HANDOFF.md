# Маршруты Kiberkit Mini — передача заказчику

Дата: 08.12.2026. Прокси: `127.0.0.1:7890` (HTTP и SOCKS5), системный прокси включён.
Рабочая копия: `C:\OpenCode\KiberkitMini`. Профиль:
`C:\OpenCode\KiberkitMini\configs\client1\profiles\client1.yaml`.

## AMD

`drivers.amd.com` — **DIRECT**. Вариант через VPS проверен и отвергнут:
10 МБ через VPS дали `000` за 5 с, в логе таймаут к `23.12.156.165:443`.
DIRECT стабилен, но Akamai требует браузерные заголовки.

- URL:
  `https://drivers.amd.com/drivers/installer/26.20/whql/amd-software-adrenalin-edition-26.11.2-minimalsetup-261118_web.exe`
- Размер: `48 361 360` байт.
- DIRECT, 10 МБ: `206`, 1,61 с, 6,5 МБ/с.
- Через `127.0.0.1:7890`, 10 МБ: `206`, 4,16 с, 2,5 МБ/с.
- `HEAD` с браузерным UA: `200`, `Content-Length: 48361360`.

Рабочая команда:

```powershell
curl.exe -L --http1.1 `
  -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" `
  -e "https://www.amd.com/" `
  -x http://127.0.0.1:7890 `
  -o "C:\Users\Paul\Downloads\amd-adrenalin-26.11.2-websetup.exe" `
  "https://drivers.amd.com/drivers/installer/26.20/whql/amd-software-adrenalin-edition-26.11.2-minimalsetup-261118_web.exe"
```

Без User-Agent/Referer Akamai отдаёт `302` на `Download-Incomplete.html`
с `Content-Length: 0` — это не сетевой обрыв. `HEAD` без UA для этой
ссылки не является проверкой.

## Каталог Microsoft

`catalog.update.microsoft.com` — **DIRECT**.

- `Search.aspx?q=KB5044284` — `200`, 58 542 байта, 28 ссылок / 18 строк
  и через прокси, и напрямую.
- `api.catalog.update.microsoft.com` не существует (DNS fail).
  Пустая таблица — если код ходит в этот API; нужен HTML `Search.aspx`.

## Остальные маршруты

| Сайт | Маршрут |
|---|---|
| `avito.ru` | DIRECT |
| `www.avito.st` (CSS/JS) | VPS |
| `*.img.avito.st` | DIRECT |
| `aliexpress.ru` + auth-домены `.com` | DIRECT |
| `aliexpress.com` | VPS |
| `telegram.org` | VPS |
| `td.telegram.org` | WARP |
| Telegram DC IP-диапазоны | VPS |
| `drivers.amd.com` | DIRECT |
| `catalog.update.microsoft.com` | DIRECT |

Telegram в клиенте: custom SOCKS5 `127.0.0.1:7890`. В окне Мини есть
кнопка «Подключить ТГ».

## Проверка

```powershell
powershell -File C:\OpenCode\KiberkitMini\KiberkitMini.ps1 -Status
```

Ожидается: `status=running`, `port=7890`, `proxy_listen=True`,
`system_proxy_enable=1`.
