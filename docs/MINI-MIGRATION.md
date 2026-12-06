# Миграция Киберкит → Киберкит Мини

Дата: 06.12.2026. Пакет:
`https://kiberkit.duckdns.org/mini/migrate/kiberkit-mini-migrate-0.1.3.zip`
(sha256 `B345F2A97A8F914B72ED5F90F191A629754D3A566EC5B654C3DD06696A50764F`).

## Для клиента — двойной клик

1. `1-UPGRADE-TO-MINI.cmd` — обновить на Мини. Один UAC, больше ничего.
2. `2-SEND-DIAGNOSTICS.cmd` — если Telegram/сайт не работают:
   отчёт собирается и отправляется автоматически.
3. `3-ROLLBACK.cmd` — откат.
4. `4-START-MINI.cmd` — открыть трей.

Аргументы не нужны. Если старый кит не найден, `1-UPGRADE` покажет
окно выбора его папки.

## Что делает upgrade

Старый `update.bat` не умеет ставить Мини: он обновляет старую программу.
Поэтому миграция отдельная:

1. `prepare` — находит старый кит (`configs\clientN`), копирует профиль,
   `token.txt` и `machine-id.txt` в `C:\KiberkitMini`, ставит программу
   Мини. **Не запускает** её и не трогает прокси.
2. Пользователь запускает старый `Uninstall.bat -Yes -KeepSettings`
   (один UAC). Он останавливает старый app/службу, убирает автозапуск,
   сохраняет профиль и папку кита.
3. `finish` — проверяет, что служба старого кита не работает, запускает
   Мини на 7890, проверяет API/прокси, включает автозапуск.
   Трей открывается `C:\KiberkitMini\Start-Mini.cmd` или после
   перезагрузки.

`rollback` останавливает Мини, снимает автозапуск и прокси.

## Важно

- `finish` **отказывается** работать, если `KiberportalXHelperService`
  ещё запущена: это защита от конфликта TUN/прокси. Сначала старый
  uninstaller, потом finish.
- Не запускать `finish` на рабочей машине владельца: он переключает
  системный прокси на Мини. Для теста — client4/VM.
- 06.12 при первой проверке на живой машине скрипт убил KiberportalX
  **до** проверки службы и снял прокси. Это исправлено: проверка службы
  теперь первая, до kill/сброса. Интернет восстановлен (live 7890=204,
  прокси 1/127.0.0.1:7890), старый кит работает.
- `prepare` проверен на копии старого кита. Полный `finish` на реальном
  старом ките ещё не прогонялся — client4 будет первым; при сбое есть
  ручной fallback:
  `powershell -File C:\KiberkitMini\KiberkitMini.ps1 -Start -ProfileName client4`
  и `Migrate-To-Mini.cmd rollback`.

## Команды для client4

```cmd
:: распаковать пакет, затем:
Migrate-To-Mini.cmd prepare
:: если кит не найден:
Migrate-To-Mini.cmd prepare -OldKit "C:\Kiberkit" -Client client4
```

Затем elevated cmd:

```cmd
"C:\Kiberkit\Uninstall.bat" -Yes -KeepSettings
```

Потом:

```cmd
Migrate-To-Mini.cmd finish
```

Проверка: браузер/Telegram, трей `Start-Mini.cmd`, Check-Site.
Откат: `Migrate-To-Mini.cmd rollback`.
