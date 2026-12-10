# Киберкит Админ (этап 2, read-only)

Локальное Windows-приложение для просмотра состояния Киберкита. Ничего не
меняет: нет approve/revoke, нет записи в реестр, `wg0.conf`, профили или
настройки Mini.

## Запуск

`Start-Admin.cmd` или:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\KiberkitAdmin.ps1
```

## Источники

- локальный Mini — `KiberkitMini.ps1 -Status`;
- реестр клиентов — старый `data\clients.json` (автоопределение) или путь в
  `settings.json`;
- отчёты — `artifacts\inbox` старого проекта или свой путь;
- сервер — read-only команды SSH (`hostname`, `docker ps`, `awg show`,
  `awg --version`, `amneziawg-go --version`);
- проверка ресурсов — `curl.exe` через `127.0.0.1:7890` и напрямую.

Проверка pending заявок появится после control API этапа 3; сейчас админка
показывает локальный `admin\data\requests.json`, если он есть.

## Настройки

`settings.example.json` → `settings.json` (файл в gitignore). Пустые пути
означают автоопределение.

## Ограничения этапа

- только чтение;
- нет approve/reject/revoke;
- отчёты читаются из старого inbox, новый `/api/v2/report` ещё не подключён;
- сервер опрашивается по SSH, без публичного admin API.
