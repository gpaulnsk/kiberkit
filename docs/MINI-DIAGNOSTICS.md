# Расширенная диагностика Киберкит Мини

`Diagnose-Mini.cmd` собирает большой read-only отчёт о машине и Мини.
Ничего не останавливает, не меняет системный прокси и не арендует lease.

## Запуск

Из папки Мини:

```cmd
Diagnose-Mini.cmd
Diagnose-Mini.cmd -PreMigration
Diagnose-Mini.cmd -Send
```

Из пакета миграции (без аргументов):

```cmd
C:\MiniMigrate\2-SEND-DIAGNOSTICS.cmd
```

Он сам выбирает режим: до миграции — `-PreMigration`, после — установленный
`C:\KiberkitMini`, и отправляет отчёт.

После `prepare` пакет сам подхватывает `C:\KiberkitMini` (`-InstallDir`
подставляется автоматически). Если Мини установлен в другое место:

```cmd
Diagnose-Mini.cmd -InstallDir "D:\KiberkitMini"
```

## Что проверяется

- Windows, PowerShell, админ-контекст, свободное место.
- Версия Мини, наличие/хэш `core\mihomo.exe`, GPL-файлы.
- Профиль, наличие `token.txt` (только длина, не значение), machine-id.
- `settings.json`, `runtime.yaml`: порты, `allow-lan`, bind, TUN, DNS.
- Процесс ядра, PID, память/CPU, слушатели 7890/1053/9090 и владельцы.
- API mihomo: `/version`, `/proxies`, `/rules`, `/configs`; отдельно
  выбранный WARP-прокси и его состояние (`api_warp`).
- Системный прокси HKCU, бэкап, WinHTTP, ожидаемое значение.
- DNS, прямой gstatic, маршруты через прокси (opencode, YouTube, ya,
  Ozon, Дзен), Telegram HTTP и SOCKS5, Cloudflare trace (`warp/ip/colo`).
- Логи: размеры, число `level=error/fatal/panic`.
- Автозапуск HKCU, наличие `LaunchMini.vbs`.
- Обновление: `latest-mini.json` напрямую или через прокси, сравнение
  версий.
- TUN-адаптеры, старый `KiberportalXHelperService`, процессы
  KiberportalX/KiberportalXCore, владелец порта 7890.
- `-PreMigration`: старый кит, `configs\clientN`, client4, готовность.

## Отчёты

Пишутся в `logs\diagnostics\diagnostics-<timestamp>.txt` и `.json`.
В конце: `TOTAL PASS=… WARN=… FAIL=…` и `DIAG_RESULT=PASS|WARN|FAIL`.
`-Send` отправляет JSON на `https://kiberkit.duckdns.org/api/report`
с `X-Kit-Token` (профиль/token не печатаются).

## Для client4

- До миграции: `Diagnose-Mini.cmd -PreMigration -Send`.
- После миграции: `Diagnose-Mini.cmd -Send`.
- Если `DIAG_RESULT=FAIL`, смотреть строки `FAIL` и `api_warp`; отчёт
  уже содержит всё, что нужно, без «посмотреть глазами».
- Найденный пример: тестовый `client99` маршрутизирует Telegram в WARP,
  WARP-таймаут; live-кит 7890 Telegram открывает. Для реального client4
  диагностика покажет, воспроизводится ли это на его профиле.
