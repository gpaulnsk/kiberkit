# Киберкит Мини на новом ПК — рабочее состояние

Дата: 08.12.2026. Машина: `WIN-7cesu7clf6j`, пользователь `paul`.

## Что запущено

| Параметр | Значение |
|---|---|
| Рабочая копия | `C:\OpenCode\KiberkitMini` |
| Версия | 0.1.4, mihomo v1.19.34 |
| Профиль | `client1` — первичный слот владельца, WG `10.8.2.1/24` |
| Сервер | `46.226.165.226:51821` |
| Прокси | `127.0.0.1:7890`, DNS `1053`, API `9090` |
| Системный прокси | `1 / 127.0.0.1:7890`, бэкап исходного состояния есть |
| Автозапуск | HKCU Run `KiberkitMini` → `C:\OpenCode\KiberkitMini\bin\LaunchMini.vbs` |
| Трей и окно | запущены, окно открыто |

Профиль скопирован из первичного конфига старого проекта
`Kiber-amnezia-06.yaml`; в git он не попадает (`mini/configs/` в
gitignore). Токена/lease у слота 1 нет — это машина владельца, а не
клиентский слот; туннель работает напрямую по WG-ключу.

## Почему отдельная папка

Исходная `C:\OpenCode\Kiberkit-Mini\mini` после переноса принадлежит
`BUILTIN\Administrators`, у пользователя нет записи в `data`/`logs`.
Запускать оттуда нельзя без правки ACL. Рабочая копия создана в
`C:\OpenCode\KiberkitMini`, где запись у пользователя есть; UAC не
требуется. Исходная папка остаётся для git и обновлений.

## Проверки

- SSH `root@46.226.165.226` по ключу — OK.
- VPS: `amnezia-wg`, `amnezia-dns`, `amnezia-awg2` — Up; UDP 51821 слушает.
- WG peer `10.8.2.1/32`: handshake 1–7 с, трафик идёт.
- Через 7890: gstatic 204, Gemini 200, ChatGPT 200, ya.ru 200, YouTube 200.
- AI exit: `46.226.165.226`, `chatgpt.com` trace `warp=off`, colo HEL.
- Прямой exit: `109.174.48.53` (провайдер), RU-ресурсы идут DIRECT.
- Сайт `https://kiberkit.duckdns.org/mini/` через прокси — 200.
- Окно Мини: процесс с окном, статус «Работает».

## Доступы

- `SECRETS.local.md` восстановлен из миграционного payload и лежит в
  корне репозитория; gitignore его исключает.
- `data/admin.json` старого проекта содержит логин/пароль админки, но
  `admin_server.py` на VPS сейчас не запущен: loopback 8099 занят
  `report_api.py` (`kit-api.service`). Если админка понадобится —
  запускать отдельно, не переиспользуя 8099.
- Отчётный API `kit-api.service` работает.

## Как управлять

```powershell
# статус
powershell -File C:\OpenCode\KiberkitMini\KiberkitMini.ps1 -Status

# остановить (вернёт системный прокси)
powershell -File C:\OpenCode\KiberkitMini\KiberkitMini.ps1 -Stop

# запустить трей
C:\OpenCode\KiberkitMini\Start-Mini.cmd

# окно
C:\OpenCode\KiberkitMini\Mini-Window.cmd
```
