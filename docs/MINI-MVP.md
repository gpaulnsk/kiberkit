# Киберкит Мини — MVP-обвязка

Дата: 05.12.2026. Ветка: `feat/kiberkit-mini`. Продукт: **Киберкит Мини
0.2.0** (пилот). Ядро: mihomo v1.19.34 (`windows-amd64-compatible`).
Без Киберпортала X, без службы, без UAC, только system proxy.
Сайт: <https://kiberkit.duckdns.org/mini/>.

## Что сделано

Каталог `mini\` — самостоятельный продукт:

| Компонент | Реализация |
|---|---|
| Старт/стоп mihomo | `KiberkitMini.ps1` + `bin\mini-lib.ps1` |
| Runtime-конфиг | `data\runtime.yaml` из профиля: локальные порты, API 127.0.0.1, случайный secret, `allow-lan: false`, `bind-address: 127.0.0.1`, TUN выключен |
| System proxy | HKCU Internet Settings + `InternetSetOption`, бэкап в `data\proxy-backup.json`, восстановление прежних настроек |
| Трей | WinForms NotifyIcon: старт/стоп, профиль, прокси, автозапуск, логи, Check-Site, обновление профиля, выход; один экземпляр (mutex) |
| Окно | `bin\mini-window.ps1`: виджетный дашборд (подключение, прокси, статус, сервер, трафик, проверка сайта) + «Настройки», см. `docs\MINI-UI.md` |
| Выбор профиля | `configs\clientN\profiles\*.yaml` (список в трее) |
| Автозапуск | HKCU `Run` → `wscript.exe` → `bin\LaunchMini.vbs`, без службы и UAC |
| Логи | `logs\mini.log`, `logs\mihomo.out.log`, `logs\mihomo.err.log` |
| Lease | `bin\lease.ps1` (как в старом ките): 409/revoked блокируют старт, `allow-shared.txt` — обход |
| Check-Site | `bin\analyzer.ps1`, порт берётся из `-Proxy`, отчёт в `bin\reports\` |
| Обновление профиля | `GET /api/profile` по `X-Kit-Token`, sha256 из `latest.json`, бэкап и замена |
| Самообновление кита | `bin\update-kit.ps1`: `latest-mini.json`, sha256 zip/ядра, бэкап, замена с сохранением `configs\`, `data\`, `logs\`, `backups\`, `settings.json` |
| Удаление | `Uninstall.cmd` + `bin\uninstall.ps1`: стоп трея/ядра, возврат прокси, снятие автозапуска; `configs\` сохраняются, `-Full` удаляет всё |
| Сайт и обновления | <https://kiberkit.duckdns.org/mini/>: Caddy `/mini/`, `latest-mini.json`, zip, guide, архив версий |
| GPL | `core\LICENSE` (GPL-3.0, 35 149 байт) + `core\SOURCE-OFFER.txt` |

Ядро `core\mihomo.exe` в git не попадает (`.gitignore`), sha256 exe
`5A0231811A80B27477EBDEE15684B41946D01AFBD2114534E9A4B256125CA147`.

## Проверки

Все тесты — на изолированных портах **7891 / DNS 1054 / API 9091**;
live-кит на 7890 не останавливался.

| Проверка | Результат |
|---|---|
| SelfTest (custom profile) | PASS: API `v1.19.34`, проба `204`, 0,62 с |
| SelfTest по имени профиля `clientT` | PASS: профиль найден в `configs`, проба `204` |
| System proxy set | `127.0.0.1:7890` → `127.0.0.1:7891`, `ProxyEnable=1`, бэкап создан |
| Запрос через системный прокси | `Invoke-WebRequest` из нового процесса → `204` |
| System proxy reset | восстановлено `1 / 127.0.0.1:7890`, бэкап удалён |
| Live-кит после reset | `curl -x 127.0.0.1:7890` → `204` |
| Автозапуск | HKCU Run = `"C:\WINDOWS\System32\wscript.exe" "...\mini\bin\LaunchMini.vbs"`; удаление → значения нет |
| Трей | процесс живёт, stderr пуст; VBS-запуск поднимает трей |
| Check-Site | `ya.ru`: kit=200/332 мс, direct=200/313 мс, DNS=13 мс; отчёт 1456 байт |
| Обновление профиля (mock 127.0.0.1:8099) | sha256 ок, старый профиль заменён, `token.txt` сохранён, бэкап содержит `test.yaml` |
| Удаление (keep) | программа/bin/core удалены, `configs\` сохранены, ядро остановлено, автозапуск снят |
| Удаление (`-Full`) | папка удалена целиком |
| Сборка дистрибутива | `kiberkit-mini-0.1.2.zip`: 22 482 133 байта, 25 файлов, ядро и GPL внутри; SelfTest из распакованного zip → PASS |
| Самообновление кита (mock 127.0.0.1:8098) | 0.1.0 → 0.1.1, sha256 ок, `configs\` и `data\` сохранены, бэкап 24 файла, ядро не тронуто |
| Самообновление на проде | 0.1.1 → 0.1.2 через `https://kiberkit.duckdns.org/mini`, `bin` заменён без `bin\bin`, хэши совпали, configs/data сохранены, бэкап 0.1.1 |
| Реальный WG-профиль `client4` | WG/MASQUE: `warp=on`, opencode 200, YouTube 200, Ozon 307, Dzen 302, Play 302, Telegram SOCKS5 200; lease `PAULPC` → release |
| Lease с несколькими профилями | найден и исправлен баг: старый `lease.ps1` требовал одну папку `configs`; теперь `-Client` + `data\active-client.txt` |
| Выделенный WG-слот `client99` | `10.8.2.99`, pub `5RTSl…504=`, handshake 5 с, transfer ~23/194 КиБ, маршруты 200/302/307, lease/release |
| Windows Sandbox 0.1.2 | 31 PASS / 2 FAIL; установка, старт, маршруты, трей, автозапуск, update, uninstall PASS; FAIL — встроенный прокси Sandbox 7890 и прямой `/health.txt` |
| Сайт | `/mini/` 200, `latest-mini.json` 0.1.2, zip 200, скачанный sha256 совпал, старый сайт `/latest.json` 3.10.86 = 200 |
| `-Start -NoProxy` | системный прокси остался `7890`, бэкап не создан |
| Уборка | 7891/1054/9091 свободны, процессов mihomo нет, system proxy = 7890 |

Первый холодный запуск: API поднимается раньше mixed-port и rule-providers,
поэтому проба в SelfTest повторяется до 30 с (в тесте хватило 1 попытки
после прогрева кэша). В продакшене системный прокси ставится после
открытия портов; первые секунды возможны единичные обрывы, пока
догружаются rule-providers.

## Безопасность

- Слушают только `127.0.0.1`; `allow-lan: false`; случайный API secret.
- Reset прокси не трогает чужие настройки: без бэкапа или при другом
  `ProxyServer` ничего не меняет.
- Секреты, профили, `data\`, `logs\` — в `.gitignore`.
- Нет службы, драйвера, TUN и повышения прав. WinHTTP не меняется
  (для него нужен администратор).

## Обновление кита

`bin\update-kit.ps1` читает `latest-mini.json` (`version`, `url`, `sha256`,
`size`, `core_sha256`), принимает только `https` (или `127.0.0.1` для
тестов), проверяет sha256 zip и ядра, делает бэкап в `backups\kit-...`,
останавливает ядро и заменяет программу. `configs\`, `data\`, `logs\`,
`backups\`, `settings.json` не трогаются. `-Check` — только проверка,
`-Force` — переустановка, `-DryRun` — показать URL.

Сборка: `tools\make_mini_zip.ps1` → zip + `latest-mini.json`. Публикация:
`tools\publish_mini_site.ps1` → <https://kiberkit.duckdns.org/mini/>.
Текущий артефакт: `kiberkit-mini-0.1.2.zip`, 22 482 133 байта, sha256
`FF8850B7EBDF74447D1ACFEEFB443A26A3075119D9CC596CCE7EFF063B392311`.
Подробности — `docs\MINI-SITE.md`.

## Ограничения MVP

- Только system proxy; TUN не реализован.
- Сайт опубликован; публикация ручная, без админки и авто-деплоя.
- Трей без окна соединений/статистики, иконка одна.
- Подпись exe и автообновление по расписанию — следующий этап;
  установщик не нужен, продукт ставится из zip.
- Принудительное убийство процесса может оставить системный прокси;
  следующий старт/стоп восстановит его из бэкапа.

## Следующие шаги

1. Тестовый WG-слот `client99` / `10.8.2.99` выделен и проверен, см.
   `docs\MINI-TEST-TOKEN.md`.
2. До рабочего прототипа — `docs\MINI-RELEASE-CHECKLIST.md`: чистая
   Windows 10/11, клиентский пакет, lease/revoked, сохранность тестового
   слота, миграция с Киберкита.
3. Подпись exe (сертификат), проверка SmartScreen — по решению.
4. TUN — отдельный этап, только если понадобится.
5. Сравнение live-профиля владельца на отдельном порту.
