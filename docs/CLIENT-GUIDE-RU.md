# Киберкит: установка, обновление и правка правил

Версия схемы: **2.7.1** (18.11.2026). Инструкция написана так, чтобы её выполнил
человек, который не разбирается в компьютерах: шаги, команды, что должно
появиться на экране.

Две роли — две части:
- **Часть A** — клиент: скачать, установить, проверить, отправить отчёт.
- **Часть B** — я (разработчик): править правила, собирать и публиковать новую
  версию.

Что изменилось по сравнению со старой схемой:

| Было | Стало |
|---|---|
| кит привозили флешкой | кит скачивается с `https://kiberkit.duckdns.org` |
| версия вида `2.4.0+r372` | чистый semver `2.6.0`, правила отдельно в манифесте |
| обновление вручную | `update-kit.ps1` (sha256, бэкап, откат) |
| диагностика вручную | `analyzer.ps1` сам отправляет отчёт на сайт |
| Xray-узел в профилях | только WireGuard |
| Telegram настраивался руками | `tg-proxy.ps1` + `mtproto.txt` в профиле |

---

# Часть A. Клиент

## A1. Что нужно

- Windows 10/11 (64 бита), права администратора.
- Ссылка на сайт: `https://kiberkit.duckdns.org`.
- Личный архив профиля `clientN.zip` — его присылают отдельно (в нём ключи,
  на сайте его нет).

## A2. Куда распаковать и как скачать

Кит можно положить **в любую папку** — он не привязан к `C:\kiberkit`.
Например: `C:\kiberkit`, `D:\Apps\kiberkit`, `C:\Temp\Тест Папка\kiberkit`,
`C:\Users\Вы\Desktop\kiberkit` — работает и с пробелами, и с русскими буквами.

Ограничения (важные):
- **не** распаковывайте в OneDrive / Яндекс.Диск / сетевую папку — синхронизация
  ломает файлы и права;
- путь лучше короче 150 символов;
- **один кит на компьютер**: два комплекта конфликтуют (общий порт 7890 и службы);
- права администратора нужны только для запуска, для распаковки — нет.

1. Откройте в браузере `https://kiberkit.duckdns.org` — там кнопка
   **«Скачать киберкит»**. Прямая ссылка тоже работает:
   `https://kiberkit.duckdns.org/latest/kiberkit-<версия>.zip`
   (актуальная версия и хеш — в `https://kiberkit.duckdns.org/latest.json`).
2. Нажмите кнопку — скачается архив ~68 МБ.
3. **Снимите блокировку архива** (иначе Windows будет предупреждать при запуске):
   правый клик по скачанному файлу → **«Свойства»** → в самом низу галочка
   **«Разблокировать»** → **«ОК»**. Всё, больше ничего не нужно.

   (Для тех, кто любит командную строку: откройте папку «Загрузки», `Shift` +
   правый клик → «Открыть окно PowerShell здесь», затем
   `Unblock-File .\kiberkit-2.7.2.zip`.)

4. Распакуйте архив: правая кнопка → «Извлечь все» → укажите **свою папку**
   (например `C:\` или `D:\Apps`). Получится папка `kiberkit` с файлами внутри.
   Дальше в инструкции она называется **папка кита**; в примерах — `C:\kiberkit`.

## A3. Положить свой профиль

1. Распакуйте `clientN.zip` (ваш личный) — внутри папка `clientN`.
2. Скопируйте её в **`\configs`** внутри папки кита (в примерах — `C:\kiberkit\configs`).
3. В `\configs` должна остаться **ровно одна** папка — ваша.

Проверка: внутри папки кита есть `\configs\client22\profiles\*.yaml`.

Можно не распаковывать вручную: положите `clientN.zip` прямо в `\configs` —
кит сам распакует его при запуске и уберёт архив в `\configs\_used\`.

### Если профиль пришёл ссылкой или кодом

Владелец может выдать профиль не файлом, а двумя способами:

- **Ссылка** вида `https://kiberkit.duckdns.org/p/.../client22.zip` — откройте
  её в браузере, архив скачается сразу. Ссылка действует ограниченное время
  и ограниченное число скачиваний.
- **Код** вида `K7M4-P2QX` — откройте `https://kiberkit.duckdns.org/get`,
  введите код и нажмите «Получить профиль». Код одноразовый, действует 24 часа.

Дальше — как обычно: распакуйте скачанный архив и положите папку `clientN`
в `\configs`.

Обычный zip-файл тоже работает: если вам просто прислали `clientN.zip`,
распакуйте его по шагам выше — ссылка и код не обязательны.

## A4. Запустить (один клик)

1. Откройте `C:\kiberkit` в Проводнике.
2. **Двойной клик по `Start.cmd`** → в запросе UAC нажмите «Да».
3. Кит спросит **кнопками**: «Добавлять в автозапуск при входе в Windows?» — «Да, добавлять»
   или «Нет, спасибо». Выбор запоминается, второй раз спрашивать не будет.
4. Дальше скрипт сам: проверит версию и обновит кит, запустит его и дождётся порта 7890.
4. В окне должно появиться:

```
client: client22
version: 2.7.1
site: 2.7.1 (372 rules)
up to date
autostart installed
port 7890: True
route: Ethernet
READY: kit 2.7.1, client client22
```

Всё. Больше ничего делать не нужно: при следующем включении компьютера кит
поднимется сам (автозапуск уже настроен).

Проверка по желанию:

```
cd C:\kiberkit
powershell -ExecutionPolicy Bypass -File .\analyzer.ps1
```

Ожидается `problems: 0 of 10`.

Флаги (если нужно):
- `Start.cmd` без параметров — обычный запуск;
- `powershell -File Start-All.ps1 -NoUpdate` — без проверки обновлений;
- `-NoAutostart` — не прописывать автозапуск;
- `-Quiet` — без окна (используется автозапуском).

## A5. Если что-то не работает — отчёт

```
powershell -ExecutionPolicy Bypass -File .\analyzer.ps1 -Send
```

Скрипт сам найдёт ваш токен (лежит рядом с профилем) и отправит отчёт на сайт.
В конце будет `report sent`. Если сети нет — останется файл
`report-clientN-*.json`, его можно переслать вручную.

Жалобу опишите словами: «не открывается сайт X», «видео в канале Y не грузится».

## A6. Telegram (если пользуетесь)

В профиле лежит `mtproto.txt` с тремя ссылками на наш прокси.

```
cd C:\kiberkit
powershell -ExecutionPolicy Bypass -File .\tg-proxy.ps1 add
```

Откроются три диалога «Добавить прокси» — подтвердите все три, затем в Telegram
включите **«Автопереключение прокси»**. Проверить, что работает:

```
powershell -ExecutionPolicy Bypass -File .\tg-proxy.ps1 status
```

Ожидается `mode: VPS proxy, port 2053` (номер порта может быть любым из трёх).

## A7. Обновление до новой версии

Обычно ничего делать не нужно: `Start.cmd` при каждом запуске сам сверяет версию
с сайтом и обновляет кит (с проверкой sha256 и бэкапом). Профиль при этом не
трогается.

Если хотите обновить вручную:

```
cd C:\kiberkit
powershell -ExecutionPolicy Bypass -File .\update-kit.ps1 -Check
powershell -ExecutionPolicy Bypass -File .\update-kit.ps1
```

Если что-то пошло не так:

```
powershell -ExecutionPolicy Bypass -File .\update-kit.ps1 -Rollback
```

## A8. Чего делать нельзя

- Удалять `configs\clientN` — это ваши ключи.
- Копировать в `configs\` чужие профили.
- Запускать `uninstall.ps1` без предупреждения: он удаляет и настройки.

---

# Часть B. Разработчик (дома)

## B1. Где что лежит

| Что | Путь |
|---|---|
| Депозиторий | `C:\Temp\!OpenCode-Киберпортал` |
| Правила (источник истины) | `rules\base.yaml` |
| Профили клиентов (ключи, gitignore) | `kiberkit\configs\clientN` |
| Staging-сборка | `build\profiles\clientN` |
| Раздача | `kiberkit-client-distr\` |
| Сайт | `https://kiberkit.duckdns.org` (VPS `/var/www/kit`) |
| Токены и MTProto-секреты | `artifacts\kit-tokens.json`, `artifacts\tg-secrets.json` (gitignore) |
| Секреты VPS/DuckDNS | `SECRETS.local.md` (gitignore) |

## B2. Правка правил

1. Откройте `rules\base.yaml`, добавьте правило **в начало списка**:

```yaml
rules:
  - DOMAIN-SUFFIX,example.ru,DIRECT
```

Группы: `DIRECT`, `ChatGPT-Швеция` (VPS), `WARP`.

2. Соберите staging и проверьте:

```
python tools\build_profiles.py --write
python tools\build_profiles.py --verify
```

3. Примените к боевым профилям (бэкап + проверка + автo-откат + пересборка):

```
powershell -File tools\promote_profiles.ps1
```

Ожидается `PROMOTE OK`. В конце — `verify_kit.py` = PASS.

## B3. Перезапуск у себя (правила в живое ядро)

```
powershell -ExecutionPolicy Bypass -File tools\apply_rutracker.ps1
```

Лог: `C:\Temp\kiberportal-switch\rutracker.txt`, ждём `allOk=True`.

## B4. Новая версия и публикация

1. Поднимите версию: `VERSION` → `2.6.1` (и запись в `CHANGELOG.md`).
2. Соберите и выложите на сайт:

```
powershell -File tools\publish_release.ps1
```

Скрипт собирает архив кита и профили, считает sha256, пишет `latest.json`,
загружает на VPS и **проверяет через HTTPS**. Ожидается `PUBLISH OK`.

3. Тег и пуш:

```
git add -A
git commit -m "release(kit): 2.6.1"
git tag -a kiberkit-2.6.1 -m "..."
git push hub HEAD:refs/heads/kiberportal/main
git push hub kiberkit-2.6.1
```

4. Клиенту отправьте **только** его `kiberkit-client-distr\client-profiles\clientN.zip`
(в нём ключи, токен и `mtproto.txt`). Архив кита он скачает сам с сайта или
получит ссылку из `latest.json`.

## B5. Откат

| Что | Как |
|---|---|
| Правила/профили | `powershell -File tools\rollback_profiles.ps1` (последний бэкап) |
| Код/документация | `git checkout kiberkit-2.6.0 -- .` или `git checkout <тег> -- tools rules` |
| Версия у клиента | `update-kit.ps1 -Rollback` |
| Сайт | выпустить предыдущий тег заново: `VERSION` → старая, `publish_release.ps1` |

## B6. Приём отчётов от клиентов

```
python tools\ingest_reports.py
```

Забирает отчёты с VPS (`/opt/kit-inbox`) и пишет `artifacts\rule-proposals.md`:
домены-кандидаты в `DIRECT`/VPS и мёртвые хосты, с числом клиентов.
Дальше — глазами: правите `rules\base.yaml` (B2), собираете версию (B4).

## B7. Полевой выезд (если без интернета у клиента)

Полный вариант — `docs\CLIENT-GUIDE-RU.md` (раздел «Полевой выезд») и
`docs\FIELD-CYCLE.md`. Коротко:

```
powershell -File tools\field\make_field_kit.ps1 -Client 22 -Out E:\kiber-field
```

на месте — `field.ps1`, `collect.ps1`, `bring_back.ps1` (см. документ).

---

# Часть C. Если что-то не так

| Симптом | Что делать |
|---|---|
| `update-kit.ps1` пишет `sha256 mismatch` | файл побился: запустите ещё раз, при повторе — скачайте вручную с сайта |
| `kit did not start (port 7890)` | `update-kit.ps1 -Rollback`, затем `Start.bat` |
| `analyzer` показывает `problems: 3` | это и есть повод для отчёта: `analyzer.ps1 -Send` |
| `report sent` не появился | проверьте `configs\clientN\token.txt`; без сети пришлите JSON вручную |
| Telegram не подключается | `tg-proxy.ps1 status`; если `reach ... = False` — порт блокируется, переключитесь на другой в Telegram |
| Сайт `kiberkit.duckdns.org` не открывается | проверьте `Resolve-DnsName kiberkit.duckdns.org`; IP должен быть `46.226.165.226` |
| Профиль «потерялся» после обновления | он в бэкапе `%TEMP%\kiberkit-backups\before-*`; либо `update-kit.ps1 -Rollback` |
