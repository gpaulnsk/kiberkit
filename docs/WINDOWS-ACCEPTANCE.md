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
