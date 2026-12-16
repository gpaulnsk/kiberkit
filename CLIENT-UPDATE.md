# Выдача и обновление Киберкита (схема 2.6.0)

Обновлено 18.11.2026. Кит теперь раздаётся **через сайт**, а клиенту лично
передаётся только его профиль.

## 1. Что где

| Что | Где | Кому |
|---|---|---|
| Архив кита (~68 МБ) | `https://kiberkit.duckdns.org/latest/kiberkit-<версия>.zip` (кнопка на главной) | всем |
| Манифест | `https://kiberkit.duckdns.org/latest.json` — версия, число правил, `rules_sha256`, sha256 архива | всем |
| Старые версии | `https://kiberkit.duckdns.org/archive/<версия>/` (не больше трёх) | при откате |
| Профиль клиента | `kiberkit-client-distr\client-profiles\clientN.zip` (0.25 МБ) | **лично** клиенту: внутри ключи, токен, `mtproto.txt` |
| Точные версии | `releases/<версия>/` + `SHA256SUMS` | для истории |

Профили **не публикуются** на сайте: там только программа и правила.

## 2. Как выдать новому клиенту

1. Убедитесь, что версия собрана и выложена: `python tools\verify_kit.py` = PASS,
   `latest.json` отдаёт нужную версию.
2. Отправьте клиенту:
   - ссылку на сайт (или сразу ссылку из `latest.json`);
   - его `clientN.zip`.
3. Клиент следует `docs\CLIENT-GUIDE-RU.md`, часть A:
   скачать → `Unblock-File` → распаковать в `C:\kiberkit` → положить профиль в
   `configs\` → `Start.bat` → `analyzer.ps1`.

## 3. Как обновить существующего клиента

Клиент сам, от адКиберкитстратора:

```
cd C:\kiberkit
powershell -ExecutionPolicy Bypass -File .\update-kit.ps1 -Check
powershell -ExecutionPolicy Bypass -File .\update-kit.ps1
```

`update-kit.ps1`: сравнивает версии, скачивает архив, сверяет **sha256**, делает
бэкап, заменяет программу и правила, **профиль не трогает**, запускает кит.
Откат — `update-kit.ps1 -Rollback`.

Если у клиента нет интернета — привозите флешкой (`docs\FIELD-CYCLE.md`).

## 4. Отчёты о проблемах

```
powershell -ExecutionPolicy Bypass -File .\analyzer.ps1 -Send
```

Анализатор проверяет контрольные и указанные домены по трём маршрутам, сам берёт
персональный токен из профиля и отправляет JSON на сайт (`/api/report`).
Отчёты складываются в `/opt/kit-inbox`, дома забираются:

```
python tools\ingest_reports.py
```

и превращаются в `artifacts\rule-proposals.md` — кандидаты в `DIRECT`/VPS.

## 5. Telegram

В профиле — `mtproto.txt` с тремя ссылками (порты 2443/2053/10443, fake-TLS).
Клиент добавляет их и включает автопереключение:

```
powershell -ExecutionPolicy Bypass -File .\tg-proxy.ps1 add
powershell -ExecutionPolicy Bypass -File .\tg-proxy.ps1 status
```

У каждого клиента **свой секрет**; на VPS `USERS` = 21 запись (владелец + 20).

## 6. Проверка комплекта перед выдачей

```
python tools\verify_kit.py                  # PASS 20/20
python tools\build_profiles.py --verify     # 0 problems
powershell -File tools\publish_release.ps1  # PUBLISH OK (если новая версия)
```

В профиле клиента обязательно есть: `profiles\*.yaml`, `shared_preferences.json`,
`token.txt`, `mtproto.txt`.

## 7. Слоты

| Слот | IP | Профиль |
|---|---|---|
| 3 | 10.8.2.3 | `client3.zip` |
| 4 | 10.8.2.4 | `client4.zip` |
| … | … | … |
| 22 | 10.8.2.22 | `client22.zip` |

Один слот = одно устройство. Слот 2 (`10.8.2.2`) — сервер, клиентам не выдаётся.

## 8. Версии

Схема: `2.<этап>.<правка>` (semver, без суффиксов). Число правил и их хеш — в
`latest.json` (`rules`, `rules_sha256`). Каждый выпуск: тег `kiberkit-X.Y.Z`,
запись в `CHANGELOG.md`, архив на сайте, профили пересобраны.
