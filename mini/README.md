# Киберкит Мини

Тонкий менеджер поверх upstream **mihomo** (Clash.Meta) без Киберпортала X:
без службы, без helper-процесса, без UAC. Работает в режиме системного
прокси (`127.0.0.1:7890`), TUN не используется.

Версия: `0.2.0` (пилот). Ядро: mihomo **v1.19.34**
(`windows-amd64-compatible`, zip sha256
`CD6738D4648CC1A5F48049A1343B697AB510889D648F045C5C780FC1AB443A79`).
Сайт: <https://kiberkit.duckdns.org/mini/>.

## Состав

```
mini\
  KiberkitMini.ps1        трей + CLI
  Start-Mini.cmd          запуск трея (скрыто)
  Stop-Mini.cmd           остановка ядра и снятие прокси
  Install-Autostart.cmd   автозапуск HKCU (без UAC)
  Remove-Autostart.cmd    убрать автозапуск
  Check-Site.cmd          диагностика сайта (analyzer)
  Uninstall.cmd           удаление (с сохранением configs по умолчанию)
  Update-Kit.cmd          обновление программы по latest-mini.json
  settings.json           создаётся при изменении настроек
  bin\
    mini-lib.ps1          запуск/останов, runtime-конфиг, прокси, профили
    lease.ps1             аренда профиля (как в старом ките)
    analyzer.ps1          Check-Site
    ru-lib.ps1 / ru.txt  локализация
  core\
    mihomo.exe            ядро (в git не попадает)
    SOURCE-OFFER.txt      GPL-3.0, исходники v1.19.34
  configs\clientN\        профиль клиента: profiles\*.yaml + token.txt
  data\                   runtime.yaml, secret.txt, кэш (в git не попадает)
  logs\                   mini.log, mihomo.out.log, mihomo.err.log
```

## Установка

1. Положить папку `mini` на диск.
2. Положить ядро `mihomo.exe` v1.19.34 в `mini\core\`.
3. Положить профиль клиента в `mini\configs\clientN\`: один `*.yaml`
   в `profiles\` и `token.txt`.
4. Запустить `Start-Mini.cmd`. В трее появится значок «Киберкит Мини».

При первом запуске менеджер:

- собирает `data\runtime.yaml` из профиля: `mixed-port`, локальный DNS,
  `external-controller` на `127.0.0.1`, случайный `secret`,
  `allow-lan: false`, `bind-address: 127.0.0.1`, TUN принудительно выключен;
- запускает `mihomo.exe -d data -f data\runtime.yaml`;
- ждёт API и открытия портов;
- при необходимости ставит системный прокси и сохраняет предыдущие
  настройки в `data\proxy-backup.json`;
- проверяет lease профиля (если есть `token.txt`).

При остановке прокси восстанавливается из бэкапа (не просто сбрасывается),
lease освобождается. Если ядро упало, трей снимает прокси и показывает
предупреждение.

## Окно

Двойной клик по значку в трее или «Открыть окно» — виджетный дашборд
(`Mini-Window.cmd`, `bin\mini-window.ps1`): подключение, системный прокси,
статус, сервер/exit, трафик, проверка сайта. «Настройки» — профиль,
автозапуск, логи, обновление кита. Набор виджетов фиксированный,
без редактора.

## Трей

- Открыть окно.
- Запустить / Остановить.
- Профиль: список папок `configs\clientN`.
- Системный прокси: включить/выключить (применяется только когда ядро
  запущено).
- Автозапуск: HKCU `Run`, значение `KiberkitMini` (wscript + VBS,
  без службы и UAC).
- Логи, Check-Site, Обновить профиль, Выход.

Второй экземпляр трея не запускается (mutex).

## CLI

```powershell
powershell -File KiberkitMini.ps1 -Status
powershell -File KiberkitMini.ps1 -Start   -NoProxy
powershell -File KiberkitMini.ps1 -Stop
powershell -File KiberkitMini.ps1 -ProxyOn
powershell -File KiberkitMini.ps1 -ProxyOff
powershell -File KiberkitMini.ps1 -SetAutostart
powershell -File KiberkitMini.ps1 -RemoveAutostart
powershell -File KiberkitMini.ps1 -SelfTest -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091 -ProfilePath ..\poc\data\config.yaml
```

`-SelfTest` запускает ядро, ждёт пробу через прокси (до 30 с, cold start
rule-providers), печатает `SELFTEST_RESULT=PASS|FAIL`, останавливает ядро.
Системный прокси в SelfTest не трогается.

## System proxy

Меняется только пользовательский WinINET (HKCU Internet Settings) +
`InternetSetOption`. WinHTTP не меняется: для него нужен администратор,
а «Мини» работает без UAC. Если текущий прокси указывает не на наш порт,
reset ничего не делает. Без сохранённого бэкапа reset также ничего не
делает — чужие настройки не затираются.

При отключении, выходе из трея, удалении, обновлении кита и падении ядра
исходное состояние прокси возвращается. Если бэкап потерян, а прокси
указывает на неработающий порт «Мини» (нет слушателя), прокси
выключается — клиент сохраняет прямой интернет. Живой или чужой прокси
на этом порту не трогается. То же восстановление выполняется при старте
трея и перед запуском ядра, если остался «мёртвый» прокси от прошлой
сессии.

## Check-Site

`Check-Site.cmd` берёт URL из буфера обмена (или спрашивает), проверяет
через прокси, напрямую и по DNS, сохраняет отчёт в `bin\reports\`
и отправляет его на `https://kiberkit.duckdns.org/api/report` при наличии
токена. Порт прокси берётся из `-Proxy` (по умолчанию 7890).

## Обновление профиля

Из трея: «Обновить профиль». Скачивается `latest.json`, затем
`GET /api/profile` с `X-Kit-Token`, проверяется sha256 из манифеста,
текущий профиль уходит в `backups\profile-<timestamp>`, новый
распаковывается на место. Токен сохраняется.

## Обновление кита

`Update-Kit.cmd` (или `bin\update-kit.ps1 -Check`) читает
`latest-mini.json` с сайта `https://kiberkit.duckdns.org/mini`:
версия, url, sha256, size, core_sha256.
Скачивает zip, проверяет sha256 (и ядро), делает бэкап в
`backups\kit-<версия>-<время>`, останавливает ядро и заменяет программу,
сохраняя `configs\`, `data\`, `logs\`, `backups\`, `settings.json`.
После обновления перезапустить `Start-Mini.cmd`.

Сборка релиза: `tools\make_mini_zip.ps1` → `artifacts\mini\...zip`
и `latest-mini.json`. Публикация: `tools\publish_mini_site.ps1` →
<https://kiberkit.duckdns.org/mini/>.

## Безопасность

- API и прокси слушают только `127.0.0.1`; `allow-lan: false`.
- API защищён случайным секретом (`data\secret.txt`).
- Секреты, `configs\`, `data\`, `logs\` не попадают в git.
- Нет службы, драйвера, TUN и повышения прав.

## Удаление

`Uninstall.cmd` останавливает трей и ядро, восстанавливает системный прокси
из бэкапа, снимает автозапуск, освобождает lease и удаляет программу.
По умолчанию `configs\` (ключи клиента) сохраняется; `-Full` удаляет
и его. Запуск без `-Force` спрашивает подтверждение.

## GPL

mihomo распространяется по GPL-3.0. Версия закреплена, исходники и текст
лицензии — `core\SOURCE-OFFER.txt`, полный текст GPL-3.0 — `core\LICENSE`.
При раздаче бинарника исходники доступны по указанной ссылке на тег
v1.19.34.

## Ограничения MVP

- Только system proxy; TUN не реализован.
- Нет самообновления самого кита (только профиля).
- Трей минимальный: без окна соединений и статистики.
- Принудительное завершение процесса может оставить системный прокси;
  следующий запуск/останов восстановит его из `data\proxy-backup.json`.

## Разработка

Тестовый контур — порты 7891/1054/9091, live-кит на 7890 не трогается:

```powershell
powershell -File mini\KiberkitMini.ps1 -SelfTest -ProfilePath poc\data\config.yaml -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091
```

Проверка system proxy (кратковременно переключает 7890 → 7891 → 7890):

```powershell
powershell -File mini\KiberkitMini.ps1 -Start -ProfilePath poc\data\config.yaml -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091
powershell -File mini\KiberkitMini.ps1 -Stop  -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091
```
