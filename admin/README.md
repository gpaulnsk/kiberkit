# Киберкит Админ (этап 5)

Локальное Windows-приложение: обзор, заявки, клиенты, сервер, отчёты и
проверка ресурсов. Legacy-реестр показывается вместе с клиентами control API.
Запись включается галочкой «Разрешить изменения» и требует подтверждения.

## Запуск

`Start-Admin.cmd` или:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\KiberkitAdmin.ps1
```

## Источники

- локальный Mini — `KiberkitMini.ps1 -Status`;
- старый реестр — `data\clients.json` (автоопределение);
- control API — `python3 /opt/kiberkit-control/kkctl.py` по SSH;
- старые отчёты — `artifacts\inbox`;
- новые отчёты — `/api/v2/admin/reports` через `kkctl`;
- сервер — SSH (`hostname`, `docker ps`, `awg show`, версии);
- проверка ресурсов — `curl.exe` через `127.0.0.1:7890` и напрямую.

## Запись

- **Заявки:** approve с необязательным слотом (пусто = авто) или reject.
- **Клиенты:** revoke только для записей source=`control`; legacy-клиенты не
  отзываются через control API.
- Approve/revoke выполняются на VPS: `kkctl.py` меняет `wg0.conf` и живой
  peer, с бэкапом и откатом.
- Перед действием нужно включить «Разрешить изменения»; каждое действие
  подтверждается диалогом.

## Ограничения этапа

- Профиль при approve пока один шаблон (`MATCH,VPS`).
- Pending UI админки показывает заявки control API; локальный `requests.json`
  больше не используется.
- Старые клиенты и старый сайт не изменяются.
- Публичного admin API нет: только SSH/loopback.
