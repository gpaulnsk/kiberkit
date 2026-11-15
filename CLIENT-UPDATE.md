# Обновление установленных клиентов (WG PSK → без PSK)

Обновлено 31.10.2026. Касается **только WireGuard-конфигов, выданных до 18.10**
(в них есть строка `preshared-key`). Xray-конфиги `client1…client10` менять не
нужно — UUID и REALITY-ключи не менялись.

## Кому нужно обновление

- Если в `configs\clientN\profiles\*.yaml` есть `preshared-key` — клиент не
  подключится к серверу (с 18.10 сервер работает без PSK).
- Если строки нет — конфиг уже актуальный, менять не нужно.
- Новые слоты 13–22 и слот 12 — только в новой раздаче, старых конфигов у них нет.

## Что отправить

Готовые папки: `dist\client-updates\clientN\` (содержат `profiles\` и
`shared_preferences.json`). Это ровно содержимое `kiberkit\configs\clientN`.

В каждом профиле теперь **два узла**: AmneziaWG (основной) и Xray
VLESS+REALITY (fallback, группа `ChatGPT-Швеция`, по умолчанию WG). Если на
сети клиента TCP 8443 закрыт (как на текущем ISP), Xray-fallback не
подключится — остаётся WG или другая сеть.

Клиенту:

1. Выйти из KiberportalX через трей.
2. Заменить папку `kiberkit\configs\clientN` полученной.
3. В `configs\` должна остаться **одна** папка — его собственная.
4. Запустить `Start.bat`; туннель поднимется сам.

Проверка на месте (должно быть пусто):

```
findstr /I "preshared-key" kiberkit\configs\clientN\profiles\*.yaml
```

## Слоты и папки обновления

| Слот | IP | Папка |
|------|----|-------|
| 3 | 10.8.2.3 | `dist\client-updates\client3\` |
| 4 | 10.8.2.4 | `dist\client-updates\client4\` |
| 5 | 10.8.2.5 | `dist\client-updates\client5\` |
| 6 | 10.8.2.6 | `dist\client-updates\client6\` |
| 7 | 10.8.2.7 | `dist\client-updates\client7\` |
| 8 | 10.8.2.8 | `dist\client-updates\client8\` |
| 9 | 10.8.2.9 | `dist\client-updates\client9\` |
| 10 | 10.8.2.10 | `dist\client-updates\client10\` |
| 11 | 10.8.2.11 | `dist\client-updates\client11\` |
| 12 | 10.8.2.12 | `dist\client-updates\client12\` |
| 13 | 10.8.2.13 | `dist\client-updates\client13\` |
| 14 | 10.8.2.14 | `dist\client-updates\client14\` |
| 15 | 10.8.2.15 | `dist\client-updates\client15\` |
| 16 | 10.8.2.16 | `dist\client-updates\client16\` |
| 17 | 10.8.2.17 | `dist\client-updates\client17\` |
| 18 | 10.8.2.18 | `dist\client-updates\client18\` |
| 19 | 10.8.2.19 | `dist\client-updates\client19\` |
| 20 | 10.8.2.20 | `dist\client-updates\client20\` |
| 21 | 10.8.2.21 | `dist\client-updates\client21\` |
| 22 | 10.8.2.22 | `dist\client-updates\client22\` |

⚠ Один слот = одно устройство. Не выдавать одну папку двум людям.
⚠ В папках лежат приватные ключи; `dist\` в gitignore.

## Что нового в обновлении 31.10.2026

1. **Нет `preshared-key`** — с 18.10 сервер работает без PSK, старые профили
   не подключаются вообще.
2. **Xray fallback** — второй узел `Xray_REALITY_(N-2)` в группе
   `ChatGPT-Швеция` (по умолчанию WG).
3. **OpenCode → VPS** — первые правила `opencode.ai`, `models.dev`.
4. **Дзен → DIRECT** (31.10) — `dzen.ru`, `zen.yandex.ru`, `dzeninfra.ru`,
   `yandex.net`, `yastatic.net`. Это лечит жалобы «Дзен открылся, а картинок
   нет»: картинки идут с RU-CDN (`avatars.dzeninfra.ru`), и через зарубежный
   WARP они рвутся или грузятся вечно. Теперь Дзен не зависит от
   rule-set-ов и не уходит в WARP даже если правила не докачались.
5. **rutracker.org → VPS** (15.11) — `DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция`.
   С российского маршрута трекер отдаёт 502, с VPS — 200 (проверено:
   96.5 КБ, 1.04 с). Остальные домены семейства (`rutracker.com/.net/.ws/.site/
   /top/...`) — парковки и сквоттеры, в правила не входят.

Проверка на машине клиента после замены папки:

```
findstr /I "dzen.ru,DIRECT" kiberkit\configs\clientN\profiles\*.yaml
findstr /I "preshared-key" kiberkit\configs\clientN\profiles\*.yaml
```

Первая команда должна что-то найти, вторая — ничего.

## Что отдавать клиенту (комплект целиком)

Собрать актуальный комплект: `powershell -File tools\make_kit_zip.ps1`
(вариант с одним файлом на клиента: `-PerClient 22`).

- `dist\kiberkit\kiberkit-<дата>.zip` — **67.6 МБ**: программа `KiberportalX`,
  `Start.bat`, `Install-Autostart.bat`, `update.bat`, `Uninstall.bat`,
  `uninstall.ps1`, `README.md` и пустая папка `configs\` с инструкцией.
  Профилей внутри **нет** — приватные ключи других клиентов не утекают.
- `dist\zips\clientN.zip` — **~250 КБ**: профиль конкретного клиента;
  распаковать в `configs\` (должна остаться ровно одна папка).
- либо один файл `dist\kiberkit\clientN-full.zip` — **~67.8 МБ**: базовый кит
  уже с профилем этого клиента (удобно, когда лень объяснять два шага).
- Контрольные суммы: `dist\kiberkit\CHECKSUMS.txt` (sha256 на каждый архив).

## Пакеты для отправки (zip + контрольные суммы)

```
powershell -File tools\package_client_updates.ps1
```

Скрипт заново собирает `dist\client-updates\` из `kiberkit\configs\clientN`,
затем кладёт рядом:

- `dist\zips\clientN.zip` — тот же набор в архиве (внутри папка `clientN\`),
  удобно отправлять одним файлом;
- `dist\client-updates-CHECKSUMS.txt` — sha256 профиля, `shared_preferences.json`
  и zip каждого клиента.

Проверка целостности перед отправкой и у клиента (PowerShell):

```
Get-FileHash dist\zips\client22.zip -Algorithm SHA256
```

Сверить со строкой `zip   client22.zip` в `dist\client-updates-CHECKSUMS.txt`.

## Проверка комплекта (20/20)

```
python tools\verify_kit.py
```

Проверяет каждый `kiberkit\configs\clientN`: валидный YAML, `mixed-port: 7890`,
`mode: rule`, WG-узел `ip: 10.8.2.N/24` без `preshared-key`, Xray
`Xray_REALITY_(N-2)`, группу с обоими узлами, первые два правила
`opencode.ai`/`models.dev`, уникальность приватных ключей и побайтовое
совпадение с `dist\client-updates\clientN`.

Ожидаемо: 20/20 и `RESULT: PASS`. Серверная часть отдельно:
`python tools\provision_clients.py --verify-only` (21 пир, 0 PSK, 20/20 ключей).

## Пересобрать только папки (без zip)

```
powershell -File tools\prepare_client_updates.ps1
```

Скрипт заново копирует `kiberkit\configs\clientN` в `dist\client-updates\`.
