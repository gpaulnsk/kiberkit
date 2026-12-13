# Приёмка Windows-клиента (0.1.x)

Дата: 13.12.2026. Проверки на VM 100 (`server2025`), чистая установка
из релиза `v0.1.1`, профиль `kk-wpf-test` (слот 22).

## Пройдено

| Проверка | Результат |
|---|---|
| Тихая установка setup 0.1.1 | `install_exit=0`, 494 файла, `VERSION=0.1.1`, ядро `core\mihomo.exe` |
| Self-test из установленного каталога | **PASS**: gstatic 204, deepl 200 через VPS, exit IP VPS, прокси set/reset |
| Запуск без .NET (self-contained) | Mini и Admin запускаются на ПК без `dotnet` (Admin: 414 файлов, скриншот UI) |
| Обновление (applier) | helper из `%TEMP%` → `--apply-update`, `apply_exit=0`, VERSION 0.1.2, 490 файлов, backup создан |
| Защита данных при обновлении | `settings.json` не изменился, профили 3/3, `core\mihomo.exe` не изменился |
| Битый пакет обновления | `exit=1`, VERSION остался 0.1.2, в `update.log` `FAILED Central Directory corrupt` |
| Тиxое удаление | `uninstall_exit=0`, каталог удалён, `%APPDATA%\Kiberkit\Mini` сохранён |

## Реальный ПК владельца (13.12.2026)

- Старый портативный кит `C:\OpenCode\KiberkitMini` остановлен
  (mihomo/tray), автозапуск переписан на новый exe.
- Установлен новый Mini 0.1.1, enrollment `paul-pc` → слот 24
  (`10.8.2.24`), VPN подключён.
- Системный прокси `127.0.0.1:7890`, gstatic 204, сервер видел
  handshake и трафик пира 24.
- Бэкап старого кита: `C:\OpenCode\_backup\kiberkitmini-20261213-230308`
  (settings, configs, data, VERSION, Run/Internet Settings).
- Старый кит удалён с ПК: папка `C:\OpenCode\KiberkitMini` (92 МБ) и
  задача `KiberkitMini Watchdog`; ярлык на рабочем столе и автозапуск
  ведут на новый exe.
- Обновление нового Mini возможно при работающем клиенте: установщик
  закрывает приложение на время замены, self-update применяет пакет
  через helper из `%TEMP%` (проверено на VM).
- Осталось проверить автозапуск нового Mini после перезагрузки Windows.

## 0.1.3: иконка и обновление поверх работающего клиента

- exe/окно/трей используют `assets/kit-logo.ico` (проверено извлечением
  иконки из установленного exe); призрак старого кита убран убийством
  зависшего процесса и рестартом explorer.
- `--exit` через именованное событие `KiberkitMini.Exit`: установщик
  в `PrepareToInstall` просит клиент выйти, ждёт 1.5 с и заменяет файлы.
  Для версий до 0.1.3 этот путь не работает — их обновляют вручную
  (остановить процесс, переименовать exe, поставить setup).
- Проверено: обновление 0.1.1 → 0.1.3 на ПК владельца, профиль `paul-pc`
  сохранён, VPN поднялся на 7890, gstatic 204.

## Не проверено автоматически (нужен GUI-сеанс)

- Трей: меню, скрытие окна, восстановление после аварийного завершения.
- Автозапуск: галочка в настройках, старт после перезагрузки Windows.
- Обновление через UI: `UpdateService` (манифест `latest.json`, SHA256,
  скачивание) — нужен опубликованный манифест и HTTPS-хост.
- Подпись установщика (SmartScreen) — SignPath позже.

## Как повторить

```powershell
# установка
Start-Process .\kiberkit-mini-setup.exe -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-' -Wait
# self-test
& "$env:LOCALAPPDATA\Programs\KiberkitMini\Kiberkit.Windows.Wpf.exe" --selftest --out "$env:TEMP\kk-selftest.txt"
# обновление: собрать zip с VERSION 0.1.2 и запустить helper из копии каталога
```
