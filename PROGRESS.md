# PROGRESS — КИБЕРПОРТАЛ // X (новая папка проекта)

> Для новой сессии сначала прочитать `HANDOFF.md` (статус + план P0/P1/P2),
> затем этот файл и `git log --oneline -6`.

Обновлено: 02.01.2027. Текущая версия: **0.7.14** (Windows/Android/Admin/Server, VersionCode 714) — Windows-клиент/админка на .NET 10 (запуск на Phenom II и других CPU без SSE4.2); автообновление профиля раз в час; QR-регистрация Android, автоодобрение в админках, цветные статусы; фикс статусов Windows-клиента, ComboBox и подсказок админки; формулировка «профиль зарегистрирован».

## 0.7.14 — «профиль зарегистрирован» в статусах клиентов

- **Windows/Android клиенты:** в разделе регистрации тексты `профиль уже установлен` / `профиль установлен: <name>` заменены на `профиль уже зарегистрирован` / `профиль зарегистрирован: <name>` (Windows также в `StatusLine`). Сборка VM 100: все exit 0, `dotnet test` 116/116.
- **Релиз 0.7.14:** артефакты: win zip `f0f9500d…de68f` (99 052 174 Б), setup `8cfaf21e…6900` (71 025 346 Б), admin win `57fd1865…1af7` (76 689 364 Б), server `c9b42a5f…f4f` (43 584 Б), APK `6f67ad4f…af5` (126 941 158 Б), AAB `708cd994…cd00` (124 007 539 Б), admin APK `e5d865a7…6fc3` (34 852 845 Б). GitHub release `v0.7.14` (8 ассетов), тег `v0.7.14` = `74f6405`; сайт/манифесты 0.7.14 загружены на 46 (бэкап `/root/kk-backup-0714-20270102-123442`); серверы 46/77 VERSION 0.7.14 (46 auto_approve=true, 77 false); хост обновлён `local-update-0714.ps1`: клиент/админка 0.7.14.0, прокси 7890 → 204; Android-эмулятор: client/admin 0.7.14 (versionCode 714).

## 02.01.2027 — регистрация через kiberkit.duckdns.org → control plane 46

- **Причина инцидента:** на 46 в админке включили автоодобрение для «Киберкит сервер» (`auto_approve_enabled=true`), но Caddy на 46 проксировал `handle /api/v2/request*` на `https://77.221.137.215:8452` (Delta), где автоодобрение было выключено. Заявки `2502fra65g` (`req_e3c96b85693959e9`, `req_052d40d285313877`, 04:41/04:44 UTC) создались pending в БД Delta 77 и не были видны в списке «Киберкит».
- **Фикс (по согласию пользователя):** Caddyfile на 46 — `handle /api/v2/request*` переведён на `reverse_proxy 127.0.0.1:8098`; бэкап `/root/Caddyfile.bak-request46-20270102-051726`, `caddy validate` OK, `systemctl reload caddy`, `caddy` active. Остальные маршруты (`/api/v2/admin/*`, `/api/v2/client/*`, `/join*`, `/api/v2/report`, `/api/v2/state`) уже были локальными на 46; Delta напрямую (`https://77.221.137.215:8452`) продолжает обслуживать свои существующие профили.
- **Проверка E2E:** POST `https://kiberkit.duckdns.org/api/v2/request` (name `routecheck0714`) → `auto_approved=True`, `status=pending`; GET `.../request/req_b331d20c6829088a` → `approved`, профиль и device_token есть, `control_url=https://kiberkit.duckdns.org`; заявка найдена в 46, в 77 отсутствует; тестовый `client_d3ba59c50a04373e` отозван. Автоодобрение на 46 осталось включённым; на 77 — false. Старые pending-заявки `2502fra65g` остались в БД 77 (телефону нужно переотправить заявку/заново отсканировать QR — новая заявка уйдёт на 46 и одобрится автоматически).

## 0.7.13 — чистка клиентов, статусы Windows, ComboBox и подсказки админки

- **Клиенты:** раздел «Перенос между серверами» / импорт пакета переноса удалён из Windows (`ImportTransferButton`, `ImportTransferCommand`, `ImportTransferAsync`, CLI `--import-transfer`) и Android (`TransferStatus`, `ImportTransferCommand`, `PickTransferJsonAsync`); перенос клиентов остаётся в админке (`AdminMainViewModel.MoveClientAsync`). Base `ClientTransferImporter` и его тесты сохранены для админского пакета/совместимости.
- **Windows-клиент — аудит статусов:** `CheckUpdateAsync` теперь завершает строку статуса результатом (`обновлений нет` / `доступно обновление X` / `ошибка проверки обновлений: ...`), а не оставляет «проверка обновлений...»; `SetBusy` больше не залипает в статусе после `EnrollAsync`/`ApplyUpdateAsync`/`CheckUpdateAsync` (итоговые сообщения/ошибки явные). Введён флаг `_connecting`: `ConnectionStatus` = `Отключено` / `Подключение...` / `Подключено`, не зависит от посторонних busy-операций; индикатор внизу красный/жёлтый/зелёный привязан к `ConnectionStatus`/`IsCoreRunning`. Отслеживается потеря ядра (`соединение потеряно: ядро остановлено`), `Disconnect` сбрасывает состояние без ложной потери. Если VPN отключён при системном прокси, `UpdateStateText` = `не проверялось (VPN отключён)` вместо ложного «проверка после подключения». `ApplyUpdateCommand` получает `RaiseCanExecuteChanged` после проверки. Проверено на хосте через UI Automation: `Подключено` + `обновлений нет`; тестовые прогоны 116/116.
- **Админка WPF:** `ServerColorPalette` переведена на холодные несигнальные оттенки (`#7FA8E8`, `#6EC6D9`, `#8FA0F2`, `#9E9CF0`, `#B49CEB`, `#C79AE0`, `#D89BD0`, `#A3B8D8`) — без красного/оранжевого/жёлтого/зелёного. ComboBox выбора сервера получил собственный тёмный шаблон (`ComboItemStyle`, `ContentPresenter ContentSource="Content"`), читаемые имена в свёрнутом поле и списке; проверено скриншотом: «Киберкит сервер» / «Сервер Дельта» видны на тёмном фоне. Кнопки сервера переименованы/пояснены: «ОБНОВИТЬ ДАННЫЕ» (обновить статусы и списки со всех серверов, настройки/VPS не меняет), «СОХРАНИТЬ» (сохранить параметры сервера в админке, VPS не меняется), «УДАЛИТЬ» (убрать из списка админки, VPS и клиенты не удаляются); добавлены ToolTip и строка-подсказка под заголовком. В Android-админке те же переименование и подсказка; проверено UI-деревом эмулятора (`v0.7.13`, `ОБНОВИТЬ ДАННЫЕ`, строка-пояснение).
- **Сборка/релиз 0.7.13 (02.01.2027):** VM 100 `vm-build.ps1` — все exit 0, `dotnet test` 116/116; `tools/vm-publish-release.ps1` + `build-admin-signed-071.ps1` + `build-release-0713.ps1`: Windows-клиент/админка net10 self-contained, setup (Inno Setup 6.4.3), server zip, подписанные client APK/AAB и admin APK. Артефакты: win zip `c3d6ab86…6d6bb7` (99 052 169 Б), setup `f2ac38cb…f821d` (71 036 249 Б), admin win `77946f29…3840d` (76 689 355 Б), server `e465ad13…c4d69f` (43 584 Б), APK `774ea16f…c913be` (126 941 158 Б), AAB `09314ac3…b52d` (124 007 688 Б), admin APK `c64a3a36…86684` (34 852 845 Б). GitHub release `v0.7.13` (8 ассетов); тег `v0.7.13` = `215e2c2`; 0.7.12 (`229a777`) — промежуточный релиз с тем же набором изменений, 0.7.13 исправляет видимость имён серверов в ComboBox.
- **Серверы 46/77:** VERSION 0.7.13 установлен с бэкапом `/opt/kiberkit-control/VERSION.bak-0711-*` (код `kk_control.py`/`kkctl.py` не менялся с 0.7.11); `kit-control.service` active, `kkctl status`: version=0.7.13, rules 462/455, auto_approve=false.
- **Сайт/манифесты 0.7.13:** `updates/{latest,windows/latest,android/latest}.json` и `artifacts/site/index.html` (0.7.13); загружены на 46 `/var/www/kit/` (downloads/setup/zip/apk, updates, index, guide), бэкап `/root/kk-backup-0713-20270102-035043`; HTTPS: манифесты 0.7.13, размеры скачиваний совпадают (99 052 169 / 71 036 249 / 126 941 158), index 0.7.13.
- **Хост-ПК:** `local-update-0713.ps1` (из `ci-0713`): setup exit 0, клиент/админка 0.7.13.0, `coreclr 10.0.1626.57010`; uninstall `DisplayVersion=0.7.13`, `DisplayIcon` на exe; прокси 7890 → 204 (вторая попытка после перезапуска); UI Automation: клиент `v0.7.13`, `Подключено`, `обновлений нет`; админ `v0.7.13`, `ОБНОВИТЬ ДАННЫЕ`, `СОХРАНИТЬ`, `УДАЛИТЬ`, строка-подсказка и `АВТООДОБРЕНИЕ: ВЫКЛ` видны.
- **Android-эмулятор VM 101:** установлены client/admin 0.7.13 (versionCode 713); UI-дерево клиента: в «НАСТРОЙКАХ» после `ОТКРЫТЬ НАСТРОЙКИ VPN` сразу идёт `Проверка ссылок`, раздела «Перенос между серверами» нет; админ показывает `v0.7.13`, `ОБНОВИТЬ ДАННЫЕ` и пояснение.

## 0.7.11 — QR-регистрация, автоодобрение, цветные статусы

- **Android-клиент:** кнопка подключения в выключенном состоянии теперь серая `#9A9AA0` (не выглядит включённой). В «РЕГИСТРАЦИЯ НА СЕРВЕРЕ» добавлена кнопка «ПОДКЛЮЧИТЬСЯ QR»: `QrScanPage` на `ZXing.Net.Maui.Controls` 0.10.4 (pinned) + разрешение CAMERA в манифесте; `ScanQrAsync` в `IClientPlatform`/`AndroidClientPlatform` запрашивает камеру, открывает сканер модально и возвращает QR; `ServerJoinLink.Parse` понимает и `kiberkit://enroll?...`, и `https://.../join/<base64url(server|pin|name)>`; после сканирования сервер сохраняется в `data/server.json`, заявка отправляется с `allowReregister=true`, после одобрения клиент подключается (`autoConnect=true`).
- **Админки Windows/Android:** кнопка «АВТООДОБРЕНИЕ: ВКЛ/ВЫКЛ» в блоке сервера; включение на выбранном сервере сначала выключает автоодобрение на всех остальных сохранённых серверах (при ошибке включение отменяется с сообщением). Сервер: `POST /api/v2/admin/auto-approve` (`{"enabled": bool}`), `auto_approve_enabled` в `config.json`, `kkctl.py auto-approve on|off`; `auto_approve_until` оставлен для совместимости. `IAdminServerClient`/`AdminApiClient`/`KkctlClient`/фейк в тестах расширены. В обеих админках заявки/клиенты подсвечиваются по `StatusKind`: pending — жёлто-оранжевый, approved/active — зелёный, closed (rejected/expired/cancelled/revoked) — красный; имена серверов получают детерминированный цвет `ServerColorPalette` (8 приглушённых цветов по id/имени), в WPF через `HexBrushConverter`, в MAUI через `HexColorConverter`. Свежие заявки сортируются по `Created` по убыванию по всей сводке серверов (при равенстве pending выше).
- **Проверка ссылок:** `evaluate_link` возвращает `rule_message` и добавляет его в `result`: правило добавлено/изменено/уже есть с текстом правила, либо понятная причина отказа (нет секции rules, шаблон не найден, ошибка записи, рабочий маршрут не найден, текущий маршрут работает — правило не требуется). `rule_message` добавлен в ответы `/api/v2/report`, `/api/v2/admin/report` и в `ReportResponse`/`AdminReportResult`; клиенты показывают итог. Python-проверка: 7 сценариев (added/exists/updated/no-rules/template-missing/UNREACHABLE/CURRENT) — OK.
- **Windows-установщик:** `UninstallDisplayIcon={app}\{#AppExeName}` — в «Приложениях и возможностях» иконка клиента; проверено на хосте: `DisplayIcon=C:\Users\Paul\AppData\Local\Programs\Kiberkit\Kiberkit.Windows.Wpf.exe`.
- **Сборка/релиз 02.01.2027:** VM 100 `vm-build.ps1` — все exit 0, `dotnet test` 116/116 (добавлены 4 теста: auto-approve API/kkctl/VM-взаимоисключение, статусы/цвета, share-ссылка QR). `tools/vm-publish-release.ps1` + `build-admin-signed-071.ps1` + `build-release-0711.ps1`: Windows-клиент/админка net10 self-contained, setup (Inno Setup 6.4.3), server zip, подписанные client APK/AAB и admin APK. Артефакты: win zip `0a028660…2982c` (99 052 921 Б), setup `6877a34d…8bd25` (71 031 406 Б), admin win `84eb149f…9900` (76 688 277 Б), server `b9c1c5d6…86fe8` (43 584 Б), APK `e693960c…16311` (126 957 542 Б), AAB `08b0a352…f4ddb4` (124 022 810 Б), admin APK `88bb492e…11e811` (34 852 845 Б); GitHub release `v0.7.11` (8 ассетов); CI: windows runs `53187744926`/`53187745001` success, admin-android `53187767306` success, android tag `53187744911` success.
- **Серверы 46/77:** `kk_control.py`/`kkctl.py`/`VERSION` 0.7.11 задеплоены с бэкапами `kk_control.py.bak-0711-20270102-022816` (46/77), `kit-control.service` active, `kkctl status`: version=0.7.11, rules 462/455, auto_approve=false. E2E на Delta 77 через публичный `/api/v2/request`: `auto-approve on` → `req_73062921f6db6ecc` `auto_approved=True`, poll `approved` с профилем и токеном, тестовый `client_a48c0d78fdf25da4` отозван, `auto-approve off` → false; `config.json` до/после enabled=false.
- **Сайт/манифесты 0.7.11:** `updates/latest.json` (schema 2), `updates/{windows,android}/latest.json`, `artifacts/site/index.html`; загружены на 46 `/var/www/kit/` (downloads/setup/zip/apk, updates, index, guide), бэкап `/root/kk-backup-0711-20270102-022829`; HTTPS проверено: манифесты 0.7.11, размеры скачиваний совпадают (99 052 921 / 71 031 406 / 126 957 542), index 0.7.11, ссылок admin/server нет.
- **Хост-ПК:** `local-update-0711.ps1` (бэкап прежней установки в `ci-0711`): setup exit 0, клиент/админка 0.7.11.0, `coreclr 10.0.1626.57010`; uninstall `DisplayVersion=0.7.11`, `DisplayIcon` на exe; прокси 7890 → 204 (первая попытка), клиент/админка/mihomo запущены.
- **Android-эмулятор VM 101:** установлены client/admin 0.7.11 (versionCode 711); через uiautomator подтверждены кнопка «ПОДКЛЮЧИТЬСЯ QR» в разделе регистрации, запрос разрешения камеры и страница сканера «НАВЕДИТЕ КАМЕРУ НА QR-КОД СЕРВЕРА»/«ОТМЕНА»; в админке видна кнопка «АВТООДОБРЕНИЕ: ВЫКЛ» и версия v0.7.11 (скриншоты эмулятора чёрные из-за framebuffer, UI-дерево проверено).

## 25.12.2026 — Википедия и проекты Викимедиа → VPS

- **Проверка:** напрямую из РФ все проекты Викимедиа (`wikipedia.org`, `ru./en.wikipedia.org`, `commons/meta/incubator.wikimedia.org`, `wikidata.org`, `wiktionary.org`, `wikisource.org`, `wikiquote.org`, `wikibooks.org`, `wikinews.org`, `wikiversity.org`, `wikivoyage.org`, `mediawiki.org`, `wikifunctions.org`) — timeout (блокировка/недоступность РФ-маршрута; исключение — `wikimediafoundation.org`/`upload.wikimedia.org`). До фикса они шли по `MATCH,WARP`; WARP-egress `104.28.244.74` (GeoIP RU) отдавал HTTP 200 только части страниц, а на `meta.wikimedia.org`, `wikibooks.org`, `wikivoyage.org`, `wikifunctions.org`, `wikimedia.org`, `incubator.wikimedia.org` — **429 «We suspect this request is automated»** (и HTTP/1.1-запросы curl).
- **Фикс:** 15 правил `ChatGPT-Швеция` (VPS Финляндия) после `deepmind.com`: `wikipedia.org`, `wikipedia.com`, `wikimedia.org`, `wikimediafoundation.org`, `wikidata.org`, `wiktionary.org`, `wikisource.org`, `wikiquote.org`, `wikibooks.org`, `wikinews.org`, `wikiversity.org`, `wikivoyage.org`, `wikifunctions.org`, `mediawiki.org`, `w.wiki`. Добавлены в `rules/base.yaml`, `server/profile.full.template.yaml`, живой `paul-pc.yaml` и `runtime.yaml` (бэкапы `*.bak-wikimedia-20261225-103606`), mihomo reload 204; шаблоны на 46/77 пропатчены (77 SHA `c940a39b…` = локальный шаблон, 46 `30743e3c…` с 3 доп. правилами).
- **Проверка после фикса:** Chrome headless через 7890 (HTTP/2) — 200 и корректные заголовки у `wikipedia.org`, `ru./en.wikipedia.org`, `meta.wikimedia.org`, `wikimedia.org`, `incubator.wikimedia.org`, `www.wikidata.org`, `ru.wikisource.org`, `ru.wikibooks.org`, `www.wikifunctions.org`, `commons.wikimedia.org`; через VPS Linux curl HTTP/2 — 200 у всех 20 проверенных хостов. ⚠ Через Windows curl (Schannel, только HTTP/1.1) часть Meta/Incubator может отдавать 429 и на VPS — это антибот Wikimedia по HTTP/1.1, в браузере (HTTP/2) всё открывается. Клиенты 0.7.10 подхватят новые правила автоматически при следующей часовой проверке профиля (или при запуске).

## 0.7.10 — автообновление профилей раз в час

- **Сервер:** `POST /api/v2/client/profile` (Bearer-токен устройства, только активные клиенты; тело `{"profile_sha256":"..."}`; возвращает `profile_sha256`, `changed` и YAML только при отличии от текущего `profile.full.template.yaml` под IP клиента). SHA-256 считается по UTF-8 YAML; токен/пиры не меняются. `server/README.md` обновлён.
- **Клиенты Windows/Android:** `Kiberkit.Core.Profiles.ProfileSync` проверяет SHA-256 локального профиля, скачивает новый, сверяет SHA-256, сохраняет `*.yaml.bak`, пишет через `.new` и атомарно заменяет, не трогая `device-token.txt`/`control-url.txt`/`cert-pin.txt`; `runtime.yaml` пересобирается при подключении. Windows: проверка при запуске и далее раз в час в `TickAsync`; Android: при запуске и далее `Task.Delay(1h)` в `ClientMainViewModel`; при изменении профиля активный VPN переподключается. Тесты: +5 (`EnrollmentClientTests`, `ProfileSyncTests`), всего 112/112.
- **Сборка/релиз 0.7.10 (25.12.2026):** VM 100 `vm-build.ps1` — все exit 0, `dotnet test` 112/112; GitHub Actions windows main run `51697092443` и feat `51697092423` success, android run `51697107366` success, admin-android run `51697112512` success; тег/релиз `v0.7.10` (8 ассетов + SHA256SUMS). Артефакты: win zip `18a4f87a…40244f` (101 889 146 Б, `VERSION=0.7.10`, `coreclr.dll 10.0.1626.57010`), setup `f603c47c…7bc85` (71 268 956 Б), admin win `7145e319…124e58` (79 064 655 Б), server zip `1f989d99…6cd1e` (42 985 Б, endpoint внутри), APK `7d00b9eb…a6a1aa` (125 502 107 Б), AAB `28de258d…b15c5d` (122 600 785 Б), admin APK `408cd546…df828` (34 824 173 Б).
- **Серверы 46/77:** `kk_control.py` 0.7.10 задеплоен, `kit-control.service` active, `kkctl status` version=0.7.10 (46 rules=442, 77 rules=439, auto_approve на 77 до 23:59:59 +07); бэкапы `kk_control.py.bak-0710-20261225-010350` (46) и `...-010354` (77). E2E на Delta: `req_96c95fdab8ef673a` auto-approved, профиль 28 113 Б с `category-geoblock-ru → VPS`; `client/profile` вернул `changed=false` при совпадении SHA, `changed=true` + совпавший SHA при другом хеше; тестовый `client_2316a114acfe1c93` отозван, его токен → 401; активных клиентов снова 13.
- **Сайт/манифесты 0.7.10:** обновлены `updates/{latest,windows/latest,android/latest}.json`, `artifacts/site/index.html` (badge 0.7.10), `/guide.md` (абзац про автообновление профиля раз в час), скачивания на 46; бэкап `/root/kk-backup-0710-site-20261225-010457`. Проверка HTTPS: `latest.json` 0.7.10, SHA манифестов совпадают с релизом, download 200 (размеры совпадают), `/1c/` 200, admin/server `/downloads/*` и `/updates/{admin,server}/latest.json` = 404.
- **Хост-ПК:** `local-update-0710.ps1` установил клиент/админку 0.7.10.0 (`coreclr 10.0.1626.57010`), прокси 7890 → 204; клиент при старте сам скачал новый профиль с 46: локальный `paul-pc.yaml` (30 468 Б, SHA `98392bd7…ef2cd2d`, `category-geoblock-ru → VPS`) совпадает с сервером (`changed=false`), создан `paul-pc.yaml.bak`; серверные профили всех активных клиентов уже пересобраны (`reprofile`, 46 6/6, 77 13/13).

## 25.12.2026 — все ресурсы с нероссийской геолокацией → VPS (Финляндия)

- **Причина:** `category-geoblock-ru` (773 domain + 105 keyword + 5 regexp из roscomvpn-geosite, заголовок списка — «сайты, ограничивающие функционал для российских IP») ошибочно стоял в `DIRECT` (в аудите 14.12 неверно трактован как «требует РФ-IP»). Из-за этого Adobe, Autodesk, Notion, Netflix, DeepL, Dell, Fitbit, Oculus, NotebookLM, AI Studio и сотни других ресурсов получали российский IP.
- **Фикс:** `RULE-SET,category-geoblock-ru,ChatGPT-Швеция` перенесён сразу после `private-ips`/`private-domains` и перед `category-ru`/`whitelist`/`direct-ips`; `RULE-SET,ai,ChatGPT-Швеция` перенесён туда же (раньше стоял после WARP/HODCA); `oculus.com`, `notebooklm.google`, `notebooklm.google.com` переведены с `DIRECT` на `ChatGPT-Швеция`; `windsurf.com` больше не перехватывается `whitelist`.
- **Применение:** `tools/apply_geoblock_vps.py` — `rules/base.yaml`, `server/profile.full.template.yaml`, живой `paul-pc.yaml` и `runtime.yaml` (бэкапы `*.bak-geoblock-vps-20261225-071742`), mihomo reload `PUT /configs?force=true` (204), активных правил 448; в `/rules` оба сета (`category-geoblock-ru`, `ai`) → `ChatGPT-Швеция`. Шаблоны на 46/77 пропатчены (бэкапы `.bak-geoblock-vps-20261225-001800` / `...-001803`; rules 442/439, хэши 46 `7091248…`, 77 `a509493…` = локальный шаблон).
- **Серверные копии профилей клиентов:** пересобраны из нового шаблона через `kkctl.py reprofile` для всех активных заявок — 46: 6/6, 77: 13/13, `device_hash` не менялись, `RULE-SET,category-geoblock-ru,ChatGPT-Швеция` есть у всех, `DIRECT` — 0; бэкапы БД `control.db.bak-geoblock-vps-20261225-002513` (46) и `...-002517` (77). Локальные YAML на устройствах клиентов автоматически не обновляются (клиент не тянет профиль с сервера) — нужна доставка/перевыпуск либо отдельная синхронизация профиля в новой версии клиента.
- **Проверка:** лог mihomo: `habr.com`, `windsurf.com`, `www.notion.so`, `www.netflix.com`, `www.reddit.com`, `www.adobe.com` → `match RuleSet(category-geoblock-ru) using ChatGPT-Швеция[...]`; `chat.deepseek.com`, `cursor.com` → `RuleSet(ai)`; `mail.ru`/`vk.com` остались `whitelist` → `DIRECT`. Через 7890 после фикса: habr/windsurf/notion/netflix/adobe/deepl/spotify/xbox/deezer/jetbrains/elevenlabs/fitbit/gemini/aistudio/oculus = 200 (до фикса deepl 451, dell/notion 000, netflix 403); reddit/canva/claude 403 — антибот curl. NotebookLM: 200 после повтора (единичный таймаут WG).

## 25.12.2026 — Gemini (1060): RPC и статика на VPS

- **Причина «Gemini пока недоступен в вашем регионе (1060)»:** `gemini.google.com` шёл через `ChatGPT-Швеция` (VPS, Финляндия), но RPC-домены `geminiweb-pa.clients6.google.com`, `waa-pa`/`ogads-pa`/`signaler-pa.clients6.google.com` и статика `gemini.gstatic.com` попадали в `RULE-SET,category-geoblock-ru,DIRECT` / `DOMAIN-SUFFIX,gstatic.com,DIRECT` и уходили напрямую с РФ-IP. Лог mihomo 06:59–07:02: `geminiweb-pa.clients6.google.com` → `RuleSet(category-geoblock-ru) using DIRECT`.
- **Фикс:** 11 доменных правил `ChatGPT-Швеция` перед `category-geoblock-ru`: `gemini.google.com` (было), `gemini.google`, `gemini.gstatic.com`, `clients6.google.com`, `generativelanguage.googleapis.com`, `geller-pa.googleapis.com`, `proactivebackend-pa.googleapis.com`, `aistudio.google.com`, `makersuite.google.com`, `deepmind.google`, `deepmind.com`. Живой профиль `paul-pc.yaml` и `runtime.yaml` пропатчены (бэкапы `*.bak-gemini-20261225-070742`), mihomo перезагружен `PUT /configs?force=true` (204), активных правил 448. Проверка: лог `geminiweb-pa.clients6.google.com`, `gemini.gstatic.com`, `gemini.google`, `generativelanguage.googleapis.com`, `geller-pa.googleapis.com`, `aistudio.google.com` → `using ChatGPT-Швеция[...]`; curl через 7890: `gemini.google.com/app` 200, `gemini.google` 301, `aistudio.google.com` 302, `tavily.com` 302.
- **Шаблоны:** `rules/base.yaml` и `server/profile.full.template.yaml` обновлены; на 77 и 46 `/opt/kiberkit-control/profile.full.template.yaml` пропатчен (бэкапы `.bak-gemini-20261225-000845` и `.bak-gemini-20261225-000842`).

## 25.12.2026 — сайт Kiberkit и автопринятие Дельта

- **Лендинг:** `tools/make_kiberkit_site.py` — официальное имя Kiberkit во всех текстах/заголовке/подвале (0 вхождений «Киберкит»); карточка «Скачать Kiberkit»: синяя кнопка Windows-установщика, зелёная Android APK, серые портативный Windows ZIP и «1С»; логотипы ОС слева, вертикальная колонка. Админка/сервер и их ссылки отсутствуют. Сгенерирован `artifacts/site/index.html` (8655 Б), задеплоен на 46 (`/var/www/kit/index.html`, бэкап `/root/kk-backup-079-site-20261224-235234/`); `docs/KIBERKIT-GUIDE-RU.md` (2961 Б) обновлён на Kiberkit и клиентскую версию, задеплоен как `/guide.md`. Проверка HTTPS: index 200/8655, 0 «Киберкит», 10 Kiberkit, кнопки setup/android/zip/1c; `/1c/` 200; admin/server `/downloads/*` и `/updates/{admin,server}/latest.json` = 404; `/updates/{windows,android}/latest.json` = 200. Desktop-снимок 1100px и mobile 390px (CDP: `innerWidth=390`, `scrollWidth=390`, overflow=false, кнопки 324px, SVG слева) проверены.
- **Автопринятие Дельта на 25.12.2026:** `auto_approve_until` в `/opt/kiberkit-control/config.json` = `2026-12-25T23:59:59+07:00`, бэкап `config.json.bak-auto-approve-20261224-235036`; `kit-control.service` active, `kkctl.py status`: `auto_approve=True`, version 0.7.9. E2E через `https://kiberkit.duckdns.org/api/v2/request`: `req_a5446ee8cfc7ab3d` → `auto_approved=True`, GET `approved`, `control_url=https://77.221.137.215:8452`, pin `68f0170b…b1ac`, профиль с `77.221.137.215` (не 46); тестовый клиент `client_253c87c4aa8b5f07` отозван (`revoked`), активных клиентов на Дельта 13. Caddy на 46 по-прежнему проксирует только `/api/v2/request*` на Дельту, caddy active.

## 0.7.9 — Windows-клиент/админка на .NET 10 (старые CPU, Phenom II)

- **Причина «установился, но не запускается» на Win10 + AMD Phenom II:**
  сборки 0.7.7/0.7.8 собраны под .NET 11, который требует базовую ISA
  **x86-64-v2** (SSE4.1, SSE4.2, POPCNT, CX16); Phenom II (K10) её не имеет
  (есть SSE4a, но нет SSE4.2). Проверено: в `kiberkit-win.zip` 0.7.8 лежал
  `coreclr.dll` версии 11.0.126; в 0.7.9 — 10.0.1626.
- **Фикс:** `Kiberkit.Windows.Wpf`, `Kiberkit.Admin.Wpf`, `Kiberkit.Core.Windows`
  → `net10.0-windows`; `Kiberkit.Core` → `net10.0;net11.0`; `windows.yml`
  ставит SDK `10.0.x` + `11.0.x`. .NET 10 LTS остаётся на x86-64-v1 (SSE2).
  Android и ядро mihomo (GOAMD64=v1) не менялись. Документация:
  `docs/BUILDS.md`, `docs/CLIENT-GUIDE-RU.md`.
- **Сборка/релиз 0.7.9 (24.12.2026):** VM 100 `vm-build.ps1` — все exit 0,
  `dotnet test` 107/107; WPF publish net10 — `coreclr.dll 10.0.1626`;
  Android APK/AAB 0.7.9 (708→709); GitHub Actions windows runs `51620714965`/
  `51620714852` success (в zip `kiberkit-win.zip` проверен `coreclr.dll
  10.0.1626`), android run `51620721563` success; GitHub release `v0.7.9`;
  сайт/манифесты 0.7.9 (только клиент Windows/Android + 1С; админка/сервер
  остаются только на GitHub), VERSION на 46/77 = 0.7.9; хост-клиент/админка
  0.7.9.0 (coreclr 10.0.1626), прокси 7890 → 204; на эмуляторе Android 15
  клиент и админка 0.7.9 (709) без FATAL.

## 0.7.8 — иконка Android-админки «A», автопринятие клиентов, чистка сайта

- **Иконка «Киберкит Админ» для Android:** `Resources\AppIcon\appiconfg.png`
  перерисован из `assets\kit-admin.png` (кит + красная A) в безопасную зону
  адаптивной иконки — как у Windows-админки; Windows-иконка уже была с A.
- **Автопринятие новых клиентов (24.12.2026):** на обоих VPS
  `auto_approve_until = 2026-12-24T23:59:59+07:00` в `/opt/kiberkit-control/config.json`
  (бэкапы `config.json.bak-auto-approve-20261224-065803` на 46 и
  `...-065805` на 77), `kit-control.service` перезапущен и active;
  `kkctl.py status` — `auto_approve=True` на 46 и 77 (покрывает и Windows-, и
  Android-заявки). После окончания срока автопринятие прекращается само.
- **Чистка сайта:** с `https://kiberkit.duckdns.org/` убраны карточки,
  мета-блоки и ссылки «Киберкит Админ»/«Киберкит Сервер», из `/downloads/`
  и `/updates/` удалены `kiberkit-admin-win.zip`, `kiberkit-admin-android.apk`,
  `kiberkit-server.zip`, `admin*`/`server` манифесты (перенесены в
  `/root/kk-backup-078-admin-server/`); на сайте остались клиент
  Windows/Android и раздел `/1c/`. `write-update-manifests.ps1` и
  `make_kiberkit_site.py` обновлены, чтобы будущие релизы не выкладывали
  админку/сервер на сайт; на GitHub release `v0.7.8` все ассеты сохранены.
- **Временный сервер по умолчанию — Дельта (24.12.2026):** на `46.226.165.226`
  в `/etc/caddy/Caddyfile` блок `handle /api/v2/request*` переключён с
  `127.0.0.1:8098` на `https://77.221.137.215:8452` (TLS upstream
  `tls_insecure_skip_verify`, `Host: 77.221.137.215:8452`); остальные
  API (`/api/v2/info`, `/client/*`, `/state`, `/report`, `/admin/*`)
  остались на 46, существующие клиенты 46 не затронуты. Новый клиент с
  дефолтным URL `kiberkit.duckdns.org` при регистрации (`POST /api/v2/request`
  → `GET /api/v2/request/<id>`) попадает на Дельту, получает `auto_approved`,
  `control_url=https://77.221.137.215:8452`, pin `68f0170b…b1ac` и профиль
  с endpoint `77.221.137.215`; далее работает напрямую с Дельтой. Проверка
  end-to-end: `req_99b84ebfa7057f27` → `approved`, `auto_approved=True`,
  профиль Delta (тестовый клиент `client_f68c85f2d0bfac72` отозван).
  `caddy validate` OK, reload OK, caddy active. Бэкап Caddyfile —
  `/etc/caddy/Caddyfile.bak-default-delta-20261224-*`. Автопринятие на
  Дельте действует до `2026-12-24T23:59:59+07:00`.
- **Релиз 0.7.8 (24.12.2026):** VM 100 `vm-build.ps1` — все сборки и
  `dotnet test` 107/107; signed AAB (122 589 605 Б), APK (125 489 819 Б),
  admin APK (34 815 981 Б, sha256 `fe4ef489…46f5`); GitHub Actions windows
  runs `51533547774`/`51533547606` success, android run `51533554027` success;
  GitHub release `v0.7.8` (8 ассетов, SHA256SUMS); сайт/манифесты 0.7.8
  (бэкап `/root/kk-backup-077`); VERSION на обоих VPS = 0.7.8; хост-клиент
  и админка 0.7.8.0 (бэкапы `backup-077-{client,admin}.zip`), прокси 7890 →
  204; на эмуляторе Android 15 клиент и админка 0.7.8 (708), запуск без FATAL.

## 0.7.7 — Android VPN: восстановление после сна и смены сети

- **Сайт: подраздел `1С` (24.12.2026):** `https://kiberkit.duckdns.org/1c/` —
  полная живая страница `https://rebel666.fun/82_b` (127 740 Б, 544 ссылки,
  раздел `#buh30` — 201 ссылка, релизы до 3.0.214.23 от 18.12.2026), снятая
  через Chrome с Turnstile и собранная Range-запросами по 4 КБ (одиночный
  запрос обрывается на ~40.9 с, недодав 127 740 Б). Относительные ссылки
  переписаны на `https://rebel666.fun/...`, `favicon` → `/logo-64.png`;
  на главной добавлена карточка «1С» → `/1c/` в `tools/make_kiberkit_site.py`;
  бэкап прежнего `index.html` — `/root/kk-backup-1c-20261224/`.
  **Еженедельное обновление:** `tools/update_1c_page.mjs` (SSH SOCKS-туннель
  до VPS → headless Chrome проходит Turnstile → Range-чанки по 4000 Б → сверка
  sha256 с `/var/www/kit/1c/index.html`, загрузка только при изменении с
  бэкапом в `/root/kk-backups-1c/<время>/`); задача Task Scheduler
  `Kiberkit-1C-Update` — понедельник 06:00, скрытый запуск через
  `tools/run_1c_update_hidden.vbs` (`tools/register_1c_update_task.ps1`).
  Тест 24.12.2026: `lastResult=0`, при сбое чанка в раунде 1 сработал ретрай
  (раунд 2), страница не изменилась (`unchanged`, `site check OK`).

- **Причина «засыпания»:** в профилях WireGuard не было `persistent-keepalive`
  (NAT-мэппинг оператора замолкал), mihomo v1.19.34 не пересоздаёт
  connected UDP-сокет WireGuard при смене интерфейса (mihomo#3522), а после
  долгого сна Go-таймеры/ключи WireGuard устаревают; в итоге до ручного
  переподключения трафик через VPS (включая Telegram) не шёл.
- **Android-клиент:** `MihomoAndroidConfig` добавляет
  `persistent-keepalive: 25` каждому `type: wireguard` (явное значение не
  переопределяется); `KkVpnService` отслеживает физические сети
  (`NetworkRequest` с `INTERNET` + `NOT_VPN`, т.к. default-callback у
  VPN-приложения отдаёт сам VPN), при смене сети/пробуждении
  (`ACTION_SCREEN_ON`/`ACTION_USER_PRESENT`) вызывает `rebind` и health-check
  через `127.0.0.1:7890` (`https://speedtest.net/` → `ChatGPT-Швеция`), при
  неудаче перезапускает ядро (`Establish` нового TUN fd + `startTun`) с
  повторами, ограничением частоты 20 с и отложенной проверкой `verify`; UI
  показывает `reconnecting` как «Подключение...». Тесты:
  `MihomoAndroidConfigTests` (+2, всего 107/107 на VM 100).
- **Ядро Android (AAR `android-core-v2`):** патч `WireGuard.Rebind()`
  (`BindUpdate` + keepalive), `mobile.Rebind()`; `Stop()`/`StartTun()`
  закрывают прежние WireGuard/MASQUE-адаптеры (mihomo#3468). AAR 92 596 086 Б,
  sha256 `721d451d89db84230077df25c80fc3e08f66bcff259518eb55fd4c0d0aa6f71c`,
  Release `android-core-v2`; `android.yml` `CORE_RELEASE=android-core-v2`.
- **Проверка на эмуляторе (VM 101, Android 15, APK 0.7.7/707):** старт
  `connected mihomo mihomo-mobile/3`, `play.google.com` 302 за 0.6 с;
  пробуждение — `wireguard rebind requested` → `tunnel check ok (wake)`;
  Wi-Fi off/on — `physical network available` → `wireguard rebind requested`
  → `tunnel check ok (network)` → `play.google.com` 302 за 0.33 с без
  перезапуска; мёртвый туннель + пробуждение — `tunnel unhealthy after wake,
  restarting` → `mihomo started ... (recovered after 1 attempt(s))` →
  `tunnel check ok (verify)` → `play.google.com` 302 за 0.40 с. Админка
  Android 0.7.7 (707) установлена и запускается без FATAL; тестовый клиент
  Delta `client_498c5983f8b865e0` (слот 21) отозван.
- **Релиз 0.7.7 (23.12.2026):** VM 100: `vm-build.ps1` — все сборки и
  `dotnet test` exit 0 (107/107); signed AAB (122 589 670 Б), APK (125 489 819 Б,
  sha256 `29a3cb6b…56984`), admin APK (34 815 981 Б); GitHub Actions:
  windows run `51258902857`/`51258902062` success, android run `51258920916`
  success (скачал `android-core-v2`, sha256 совпал); GitHub release `v0.7.7`
  (8 ассетов, SHA256SUMS); сайт обновлён (бэкап `/root/kk-backup-076`,
  `/latest.json` 0.7.7, все `/updates/*/latest.json` и `/downloads/*` 200,
  sha256 загруженных файлов совпадают с манифестами); VERSION на обоих VPS =
  0.7.7, в шаблоны `profile.template.yaml`/`profile.full.template.yaml`
  добавлен `persistent-keepalive: 25` (бэкапы `.bak-keepalive-*`,
  `py_compile` OK, `/api/v2/info` = 0.7.7 на 46 и на Дельте 8452); хост-клиент
  и админка 0.7.7.0 (бэкапы `backup-076-{client,admin}.zip`), прокси 7890 →
  204.

## 0.7.6 — Google Play в VPN-allowlist Android и маршрутизация Play

- **Android-клиент:** `com.android.vending`, `com.google.android.gms`, `com.google.android.gsf`
  добавлены в `ServiceCatalog` (дефолтный allowlist), `AndroidClientPlatform.AlwaysListed`
  и `VpnAllowlist` — пакеты без launcher-активности отображаются в списке и
  входят в `Effective`; одноразовая миграция `google-play-defaults.v1` добавляет их
  к существующим `vpn/included.txt`.
- **Правила Google Play:** 8 доменов Play (play.google.com, play.googleapis.com,
  android.clients.google.com, dl.google.com, dl-ssl.google.com, gvt1.com,
  gvt2.com, play-lh.googleusercontent.com) → `ChatGPT-Швеция` в `rules/base.yaml`,
  `server/profile.full.template.yaml` (локально и на обоих VPS), активном
  профиле `paul-pc` и `runtime.yaml`; через прокси 7890 все эндпоинты отвечают
  302/204/404/302 за 0.3–0.55 с (напрямую `play.google.com` — timeout, WARP — 000).
- **Неизвестные `*.ru` → DIRECT (20.12):** добавлено правило
  `DOMAIN-SUFFIX,ru,DIRECT` непосредственно перед `MATCH,WARP` в
  `rules/base.yaml`, `server/profile.full.template.yaml` (локально и на обоих
  VPS), активном профиле `paul-pc` и `runtime.yaml`; mihomo перезагружен.
  Явные правила выше (VPS/WARP/DIRECT) и `RULE-SET,category-ru` сохраняют
  приоритет; неизвестные `.ru`-домены больше не уходят в WARP.
- **windguru.cz (22.12):** через `category-geoblock-ru → DIRECT` сайт
  показывал страницу «Windguru - Service in Russia suspended»
  (`/ru_banned.php`); через VPS открывается полностью (`https://www.windguru.cz/`
  — 200, 47 134 байта). Добавлено `DOMAIN-SUFFIX,windguru.cz,ChatGPT-Швеция`
  выше списка (в `rules/base.yaml`, шаблонах локально и на обоих VPS,
  активном профиле `paul-pc` и `runtime.yaml`), mihomo перезагружен.
  Проверка через прокси 7890: 200, 47 134 байта, 0.64 с.
- **spacex.com (21.12):** `https://www.spacex.com/launches/starship-flight-16/`
  напрямую и через WARP отдавал 403, через VPS — 200. Добавлено
  `DOMAIN-SUFFIX,spacex.com,ChatGPT-Швеция` в `rules/base.yaml`,
  `server/profile.full.template.yaml` (локально и на обоих VPS), активный
  профиль `paul-pc` и `runtime.yaml`; mihomo перезагружен. Через прокси 7890:
  `200`, 3134 байта настоящей страницы SpaceX (JS-оболочка, ассеты с
  `www.spacex.com` идут тем же правилом).
- **sibkrepezh.ru (20.12):** страница каталога и картинки не догружались через
  Кит, т.к. домен не был в `category-ru`/`whitelist` и попадал под `MATCH,WARP`
  (прокси-запрос вис на 32 КБ/15 с); напрямую сайт отдавал 200 за 0.69 с.
  Добавлено `DOMAIN-SUFFIX,sibkrepezh.ru,DIRECT` в `rules/base.yaml`,
  `server/profile.full.template.yaml` (локально и на обоих VPS), активный
  профиль `paul-pc` и `runtime.yaml`; mihomo перезагружен. Проверка через
  прокси 7890: страница 77 456 байт / 200 / 0.83 с, `din603.jpg` 200/0.25 с,
  `arrow.png` 200/0.21 с.
- **Релиз 0.7.6 (20.12.2026):** VersionCode 706; CI windows success; Android
  AAB/APK (125 432 475 байт) + admin APK собраны на VM 100 (0.7.6/706);
  GitHub `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.6`; манифесты
  и артефакты на сайте обновлены (бэкап 0.7.5 — `/root/kk-backup-075`), VERSION
  на обоих VPS = 0.7.6; хост-клиент/админка обновлены до 0.7.6.0 (бэкапы
  `backup-075-{client,admin}.zip`), прокси 7890 → 204. На эмуляторе Android 15
  оба APK 0.7.6 (706), клиент запускается без FATAL (старый debug-пакет 0.1.0
  с конфликтом подписи удалён и заменён релизным). Правило в `AGENTS.md`:
  при обновлении сразу собирать все системы на все устройства без напоминания.

## 0.7.5 — маршрутизация проверки ссылок и `*.com`: WARP → VPS

- **Google Play в VPN-allowlist Android (20.12):** по умолчанию добавлены
  `com.android.vending` (Google Play), `com.google.android.gms` (Play Services),
  `com.google.android.gsf` (Services Framework) в `ServiceCatalog`, `AlwaysListed`
  и `VpnAllowlist` (пакеты без launcher-активности теперь учитываются в
  `Effective`, отображаются в списке и добавляются миграцией
  `google-play-defaults.v1` к существующим `vpn/included.txt`). Сборка
  `Kiberkit.Android.Maui` на VM 100 после восстановления VM: exit=0, 0 ошибок;
  коммит `fae3ebd`. APK/релиз 0.7.6 ещё не выпускались.
- **Google Play (20.12, после релиза):** диагностика с хоста: напрямую
  `play.google.com` не отвечает (timeout 12 с), `play.googleapis.com` 204
  ~0.33 с, `android.clients.google.com` 404 ~0.65 с, `dl.google.com` 302
  ~0.33 с; через WARP `play.google.com` также 000 (~3.8 с), остальные медленнее;
  через VPS (`ChatGPT-Швеция`) все эндпоинты 302/204/404/302 за 0.14–0.33 с.
  В профилях `googleapis.com`/`google.com` уходили в DIRECT, а Play-правил в
  развёрнутых шаблонах не было. Добавлены 8 правил `DOMAIN-SUFFIX` для
  `play.google.com`, `play.googleapis.com`, `android.clients.google.com`,
  `dl.google.com`, `dl-ssl.google.com`, `gvt1.com`, `gvt2.com`,
  `play-lh.googleusercontent.com` → `ChatGPT-Швеция` в `rules/base.yaml`,
  `server/profile.full.template.yaml` (локально и на обоих VPS), активный
  профиль `paul-pc` и `runtime.yaml`, mihomo перезагружен. Через прокси 7890:
  play.google.com 302 ~0.55 с, play.googleapis.com 204 ~0.31 с,
  android.clients.google.com 404 ~0.43 с, dl.google.com 302 ~0.33 с.
  Существующий профиль на Android-телефоне нужно перевыпустить/переустановить,
  чтобы он получил новые правила (шаблоны серверов уже обновлены).

- **Сервер (`kk_control.py`):** релизная фиксация накопленных живых правок:
  `probe_reachable` считает рабочим только HTTP 2xx/3xx (не 403);
  `probe_url` использует браузерный User-Agent; для неизвестных/недоступных
  `*.com` сначала проверяется реальный текущий WARP-маршрут (default
  `MATCH,WARP`), а при 403/ошибке WARP выбирается VPS (`ChatGPT-Швеция`) как
  резерв — даже если серверная проверка с IP VPS получила антибот-403; правило
  `DOMAIN-SUFFIX,<domain>,ChatGPT-Швеция` добавляется/обновляется.
  Для остальных доменов порядок DIRECT → VPS → WARP → CURRENT.
- **Проверено:** `matterport.com` и `my.matterport.com` — WARP 403, VPS
  (через туннель) HTTP 200; правила `matterport.com` и `my.matterport.com` →
  `ChatGPT-Швеция` в шаблоне и локальном runtime, `curl -x 7890` по show-ссылке
  → 200, напрямую → 403.
- **Релиз 0.7.5 (18.12.2026):** VersionCode 705; CI windows success; Android
  AAB/APK + admin APK собраны на VM (0.7.5/705); GitHub
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.5`; манифесты и
  артефакты на сайте обновлены (бэкап 0.7.4 — `/root/kk-backup-074`), VERSION
  на обоих VPS = 0.7.5; хост-клиент/админка обновлены до 0.7.5.0 (бэкапы
  `backup-074-{client,admin}.zip`), прокси 7890 → 204; на эмуляторе Android 15
  установлены релизные APK 0.7.5 (705) клиента и админки, запускаются без FATAL.

## 0.7.4 — установщик по ссылке сразу настроен на сервер (без второго шага)

- **Фикс выбора маршрута (17.12, после релиза):** `probe_reachable` в
  `server/kk_control.py` считал рабочим любой HTTP-код > 0, включая 403.
  Из-за этого для `matterport.com` (direct/proxy 403, VPS 200) выбирался
  `DIRECT` и добавлялось правило `DOMAIN-SUFFIX,matterport.com,DIRECT`.
  Теперь рабочими считаются только 2xx/3xx. Код обновлён и перезапущен на
  обоих VPS; шаблон на `46.226.165.226` исправлен на
  `DOMAIN-SUFFIX,matterport.com,ChatGPT-Швеция`; локальный профиль `paul-pc`
  и `runtime.yaml` на хосте обновлены и mihomo перезагружен через API:
  проверка `curl -x 7890` → HTTP 200, напрямую → 403.
- **Умолчание для `*.com`:** в `decide_route` неизвестные/недоступные `.com`
  сначала проверяют текущий WARP-маршрут (в профиле default `MATCH,WARP`):
  если proxy-probe 2xx/3xx — маршрут остаётся рабочим (CURRENT/WARP), если
  WARP даёт 403/ошибку — выбирается VPS (`ChatGPT-Швеция`) как резерв даже
  если серверная проверка с IP VPS заблокирована антиботом (403). mihomo
  delay-API для WARP может вернуть «200» при HTTP 403, поэтому для `.com` он
  не считается доказательством работы; `probe_url` использует браузерный
  User-Agent. Matterport/my.matterport: WARP реально 403 → правила
  `DOMAIN-SUFFIX,matterport.com,ChatGPT-Швеция` и
  `DOMAIN-SUFFIX,my.matterport.com,ChatGPT-Швеция`, локальный runtime
  обновлён и перезагружен, `curl -x 7890` для show-ссылки → 200 (напрямую 403).

- **Сервер (`kk_control.py`):** `/join/<token>/windows` создаёт/кэширует копию
  `kiberkit-setup.exe` с именем
  `kiberkit-setup-<host>_<port>_<pin>.exe` в `/var/www/kit/downloads/invites/`
  и отдаёт 302 на неё; при обновлении setup mtime пересоздаёт копию. Страница
  `/join/<token>` использует token-специфичные ссылки скачивания, Windows
  установщик уже несёт сервер/порт/pin в имени файла.
- **Установщик (`installer/kiberkit.iss`):** в `CurStepChanged(ssInstall)`
  читает имя своего `.exe`, парсит host/port/pin и пишет
  `%APPDATA%\Kiberkit\Client\data\server.json`. Клиент после установки сразу
  регистрируется на нужном сервере с pinned HTTPS — без «Открыть в Киберкит».
- **Проверено на VM:** скачан конфигурированный установщик
  `kiberkit-setup-77.221.137.215_8452_68f0…8b1ac.exe` (73 396 495 байт), тихая
  установка `/VERYSILENT` exit=0, установлен `Kiberkit.Windows.Wpf.exe`,
  записан `server.json`: `{"server_url":"https://77.221.137.215:8452",
  "cert_pin":"68f0170b677be3422e093dacf45fd21c8174f3fbf3b02fb4db85a95f0568b1ac","name":""}`.
- **Релиз 0.7.4 (17.12.2026):** VersionCode 704; CI windows success; Android
  AAB/APK + admin APK собраны на VM (0.7.4/704); GitHub
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.4`; манифесты и
  артефакты на сайте обновлены (бэкап 0.7.3 — `/root/kk-backup-073`), VERSION
  на обоих VPS = 0.7.4; хост-клиент/админка обновлены до 0.7.4.0 (бэкапы
  `backup-073-{client,admin}.zip`), прокси 7890 → 204.
- **Разбор заявки `desktop-s89jn73`:** заявка ушла на старый сервер, т.к. был
  пропущен шаг «Открыть в Киберкит»; правильная заявка на Дельте
  `req_cdf012de6b3417bc` одобрена, клиент активен (слот 6, `10.8.2.6`);
  на старом сервере осталась лишняя одобренная `req_74bf084ef7790133`
  (`client_30132766924dcdb5`, слот 23), на Дельте дубль pending
  `req_5e139fd352d7c846`.

## 0.7.3 — доменная ссылка для мессенджеров (полностью синяя)

- **Причина:** WhatsApp Web не делал кликабельной ссылку с IP:портом (`https://77.221.137.215:8452/join`), а `kiberkit://` не распознавался как ссылка.
- **Решение:** админка формирует normal HTTPS-ссылку на публичном домене без порта:
  `https://kiberkit.duckdns.org/join/<base64url(server|pin|name)>` — WhatsApp/Telegram
  выделяют её целиком; страница `/join/<token>` на `kk_control.py` валидирует токен,
  показывает целевой сервер/pin, сама запускает скачивание клиента под ОС
  (`/join/windows` → setup.exe, `/join/android` → APK) и оставляет кнопку
  «Открыть в Киберкит» с внедрённым `kiberkit://enroll?...`.
- **Проверено:** ссылка на Delta открывает страницу с `Server: https://77.221.137.215:8452`
  и кнопкой `kiberkit://enroll?...name=Delta`; `/join/windows` отдаёт
  `302` → `https://kiberkit.duckdns.org/downloads/kiberkit-setup.exe` →
  `application/x-msdownload`; тесты 105 PASS; серверный код развёрнут на обоих VPS.
- **Релиз 0.7.3 (17.12.2026):** VersionCode 703; тесты 105 PASS; CI windows
  success; Android AAB/APK и admin APK собраны на VM (0.7.3/703);
  GitHub-релиз `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.3`;
  манифесты `updates/*` = 0.7.3, артефакты и `index.html` выложены на сайт
  (бэкап 0.7.2 — `/root/kk-backup-072`), VERSION на обоих VPS = 0.7.3;
  хост-клиент и админка обновлены до 0.7.3.0 (бэкапы
  `backup-072-{client,admin}.zip`), прокси 7890 → 204.
  Новая ссылка в админке: `https://kiberkit.duckdns.org/join/<token>` — без
  IP:порта, полностью выделяется мессенджером.

## 0.7.2 — ссылка для мессенджера: `/join` сама скачивает клиента

- **Админка:** показывается одна обычная HTTPS-ссылка `https://<сервер>/join` и QR; длинный `kiberkit://enroll?...` убран из полей копирования (остался кнопкой «Открыть в Киберкит» на странице `/join`).
- **Сервер (`kk_control.py`):** `/join` auto-detect Windows/Android и через скрытый iframe запускает скачивание (`/join/windows` → `kiberkit-setup.exe`, `/join/android` → `kiberkit-android.apk`, `/join/download` по UA), плюс крупные кнопки ручного скачивания и кнопка «Открыть в Киберкит» с server/pin. Развёрнуто на обоих VPS; проверено: `/join/windows` → 302 → `application/x-msdownload`.
- **Релиз 0.7.2:** версия VersionCode 702; артефакты/манифесты/сайт/GitHub обновляются.

## 0.7.1 — финализация: компактная админка и читаемые заголовки

- **Админка (WPF + Android):** верхний заголовок страницы сервера теперь читаемый
  (`PageTitle` получил `InkBrush`) и сокращён до «СЕРВЕР» + `ssh / amneziawg`;
  в карточке сервера вместо «КИБЕРКИТ СЕРВЕР: НАСТРОЙКИ И СОСТОЯНИЕ» —
  подразделы **«НАСТРОЙКА»** и **«СОСТОЯНИЕ»**; состояние сервера/TLS и блок
  подключения клиентов объединены в две колонки (QR 130 px и ссылки справа от
  состояния), строки формы сжаты до 28 px, ссылки в одну строку с прокруткой;
  в Android-админке заголовки и блок QR/ссылок также компактнее.
- **Проверка:** WPF-сборка и живой скриншот на хосте (v0.7.0 DLL с правкой
  установлена в `C:\Users\Paul\.kiberkit\admin`, бэкап
  `%TEMP%\opencode\admin-0700.dll.bak`); Android-админка собирается; коммит
  `8eb08ed` в локальном hub. Функциональность 0.7.0 (self-signed TLS, pin,
  поколения, QR/deep-link, ротация) включена без изменений.
- **Релиз 0.7.1 (17.12.2026):** VersionCode 701; CI-windows success, Android
  AAB/APK и admin-android APK собраны на VM с релизным keystore (0.7.1/701);
  GitHub-релиз `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.1`
  (SHA256SUMS, win zip/setup, admin zip, server zip, android apk/aab,
  admin-android apk); манифесты `updates/*` = 0.7.1 и артефакты выложены на
  `https://kiberkit.duckdns.org/downloads/` (+ `/updates/*`, `index.html`),
  бэкап сайта 0.7.0 — `/root/kk-backup-070`. VERSION на обоих VPS = 0.7.1.
- **Хост обновлён до 0.7.1:** клиент и админка переустановлены из релизных
  zip (`%LOCALAPPDATA%\Programs\Kiberkit`, `C:\Users\Paul\.kiberkit\admin`),
  бэкапы 0.7.0 — `C:\Users\Paul\.kiberkit\backup-070-{client,admin}.zip`;
  запущены, FileVersion 0.7.1.0, прокси 7890 → 204. На эмуляторе Android 15
  установлены релизные APK 0.7.1 (701) клиента и админки (sha256 совпали с
  сайтом), оба запускаются без FATAL.

## 0.7.0 — self-signed TLS без домена: поколения сертификатов, pin, QR/deep-link, авто-ротация

- **Сервер:** `server/tls_manager.py` — выпуск self-signed сертификатов RSA-2048
  на 100 лет с IP/DNS SAN, поколения в `tls/state.json`, отдельный порт с 8443
  (443 свободен под домен), pin SHA-256. Caddy 2.6 не выбирает два сертификата
  с одинаковым SAN по разным портам в одном процессе — каждое поколение
  работает отдельным systemd-юнитом `kk-caddy-gen<id>.service` со своим
  Caddyfile (`admin off`), системный `caddy.service` в managed-режиме отключён.
  `deploy`/`rotate`/`retire`: валидация Caddyfile до применения, откат при
  сбое, удаление юнита/конфига/каталога ключей старого поколения; переход на
  домен создаёт поколение `kind=domain` с ACME, старое IP+pin остаётся до
  перехода клиентов.
- **Control plane (`kk_control.py`, `kkctl.py`):** миграции `tls_gen`,
  `GET /api/v2/info`, `GET /join` (HTML с `kiberkit://enroll?server&pin&name`),
  `POST /api/v2/client/checkin` (по `X-KK-Tls-Gen` от Caddy: отметка поколения,
  выдача текущего URL/pin, авто-retire при 0 клиентов на старом),
  `POST /api/v2/admin/tls/rotate`, блок `tls` в `/api/v2/admin/status`,
  `kkctl tls-rotate|tls-status`. Исправлен keep-alive баг: `route_post` всегда
  вычитывает тело (кэш сбрасывается в `do_POST`), иначе после rotate
  следующий запрос получал `501 ('{}GET')`.
- **Core:** `ServerJoinLink`/`CertPin`/`ClientServerSettingsStore`
  (`data/server.json`), `cert-pin.txt` в `ClientControlUrl`, `PinnedHttp`
  (SHA-256 + срок, без pin — обычная цепочка), `EnrollmentClient.Checkin/GetInfo`,
  `ServerTlsSync` (проверка нового сервера через `/api/v2/info` и переключение
  URL/pin только после успешной проверки), `QrCode` (свой QR-энкодер byte/ECC M
  + PNG), `cert_pin` в пакете переноса, поля в installer/enrollment.
- **Админки:** `ServerProfile.TlsPin`, `AdminServerStatus.Tls`,
  `RotateTlsAsync` (HTTP и kkctl), `TlsStatusText` (поколения и счётчики
  клиентов), `JoinUrl`/`JoinWindowsLink`/`JoinQrPng`, синхронизация
  ControlUrl/TlsPin после status/rotate; WPF и Android — поле TLS PIN, кнопка
  «ПЕРЕВЫПУСТИТЬ СЕРТИФИКАТ», QR, ссылки, копирование; HTTP-админка Android
  ходит через `PinnedHttp`.
- **Клиенты:** Windows — протокол `kiberkit` в HKCU + installer, pending-файл
  и событие `Kiberkit.Join` для второго экземпляра, `ProcessPendingJoinAsync`,
  `CheckTlsAsync` на старте/периодически; Android — intent-filter
  `kiberkit://enroll`, обработка cold/warm intent, pinned enrollment,
  `CheckTlsAsync` на старте. Исправлена гонка OnAppearing/OnLoaded на Android
  (лишний вызов ProcessPendingJoin из OnAppearing убран).
- **Проверено:** 105 unit-тестов PASS; VM-сборка Core/WPF/Admin/Maui/Tests и
  Android-админки PASS; реальный `PinnedHttp` против второго VPS (верный pin OK,
  неверный/пустой отклонён). На втором VPS `77.221.137.215` Python E2E:
  register→approve→poll→checkin→rotate (старое поколение остаётся с 1
  клиентом)→checkin старого порта advertises новый URL/pin→checkin нового
  поколения→старое удалено (порт закрыт, юнит и каталог удалены). После тестов
  на VPS одно текущее поколение **gen10** `https://77.221.137.215:8452`,
  pin `68f0170b677be3422e093dacf45fd21c8174f3fbf3b02fb4db85a95f0568b1ac`,
  0 активных клиентов. Ротация с 0 клиентов через HTTPS-админку также
  проверена: ответ старого порта успевает уйти, старое поколение удаляется
  отложенным таймером через 2 с (`gen9` → `gen10`).
- **Android-эмулятор (API 35):** установлен подписанный APK с изменениями;
  deep link `kiberkit://enroll?...` (URL должен быть корректно закавычен при
  передаче через adb) сохранил сервер+pin; enrollment по pinned HTTPS →
  approve на сервере → профиль установлен; после ротации gen8→gen9 и
  перезапуска клиент показал «Сертификат обновлён», сервер удалил gen8 и
  оставил gen9 (0 активных после отзыва тестового). Android-админка: QR и
  TLS-блок отрисованы (на старом сервере — fallback public URL).
- **Документация:** `docs/SELF-SIGNED-TLS.md`.
- **Релиз 0.7.0 (17.12.2026):** версия поднята до 0.7.0 (VersionCode 700);
  CI-сборки Windows/Android/Admin-Android — success; GitHub-релиз
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.7.0` (win zip, setup,
  admin-win zip, server zip, android apk/aab, admin-android apk, SHA256SUMS).
  Манифесты `updates/*` и `updates/latest.json` = 0.7.0; артефакты и манифесты
  выложены на `https://kiberkit.duckdns.org/downloads/` и `/updates/*`,
  `latest.json`/`index.html` сайта обновлены (бэкап старого сайта на VPS:
  `/root/kk-backup-066`).
- **Серверы после релиза:** `46.226.165.226` обновлён серверным пакетом
  0.7.0 (`deploy_vps.sh update`): `handled=0`, Caddy перезагружен, маршруты
  `/api/v2/info`, `/api/v2/client/*`, `/join*` добавлены, `/api/v2/info`
  отвечает version=0.7.0, статус: peers=25, активных клиентов=5, правила 417;
  `tls.managed=false` (публичный домен, pin не требуется). Второй VPS
  `77.221.137.215`: VERSION=0.7.0, gen10 `https://77.221.137.215:8452`.
- **WPF-админка 0.7.0 проверена вживую на Windows:** опубликована
  self-contained сборка, профиль «Сервер Дельта» (`77.221.137.215`) выбран
  активным; статус «ДОСТУПЕН», блок TLS показывает поколение 10, URL и pin,
  QR-код и ссылки `https://77.221.137.215:8452/join` /
  `kiberkit://enroll?...` отрисованы; версия в заголовке v0.7.0.
- **Windows-клиент 0.7.0 проверен вживую в изолированном корне
  (`KK_CLIENT_ROOT`):** запуск с аргументом `kiberkit://enroll?...` (реальный
  инсталлерный zip) открыл страницу «Профиль», карточка регистрации
  развернулась, статус «Сервер выбран: https://77.221.137.215:8452 ·
  сертификат закреплён», `data/server.json` сохранён с pin/name,
  `pending-join.txt` обработан; протокол `kiberkit` зарегистрирован в HKCU
  (временная запись после теста удалена, реальный клиентский процесс и
  `%APPDATA%\Kiberkit\Client` не затронуты).
- **Установленные компоненты обновлены до 0.7.0 (17.12):** на хосте
  `%LOCALAPPDATA%\Programs\Kiberkit` и `C:\Users\Paul\.kiberkit\admin`
  обновлены из релизных zip с бэкапами `C:\Users\Paul\.kiberkit\backup-066-*.zip`;
  запущены новые процессы (клиент/proxy 7890 → 204, админ `--tray`,
  FileVersion 0.7.0.0). На эмуляторе Android 15 установлены релизные
  `org.kiberkit.client` 0.7.0 (700) и `org.kiberkit.admin` 0.7.0 (700),
  оба запускаются без FATAL.

## 0.6.6 — админка: компактные закладки, объединённая карточка сервера, защита опасных действий

- **Сервер:** колонка вертикальных закладок сжата по тексту (Auto, без 230 px);
  карточки «Настройки сервера» и «Киберкит сервер» объединены в одну
  «КИБЕРКИТ СЕРВЕР: НАСТРОЙКИ И СОСТОЯНИЕ». При выборе сервера статус сразу
  «проверка...», идёт реальный запрос статуса/данных; ответ выбранного сервера
  применяется первым, остальные серверы грузятся параллельно; при быстром
  переключении refresh ставится в очередь (`_refreshPending`), клиенты
  потокобезопасны (`_clientsLock`).
- **Защита:** сохранение/удаление/деплой требуют «Разрешить изменения»;
  подтверждения с пояснением рисков для деплоя, удаления сервера, изменения
  сетевых параметров/токена, переноса/отзыва/перевыпуска/одобрения/отклонения,
  применения локального правила из проверки ссылок, обновления админки; WPF —
  иконка Warning для сообщений «ВНИМАНИЕ!», Android — реальный DisplayAlert
  (ConfirmAsync) и переключатель «РАЗРЕШИТЬ ИЗМЕНЕНИЯ».
- **Клиенты:** кнопка «Перенести клиента», затем выбор сервера, «Отозвать
  клиента» справа; ComboBoxItem в WPF контрастный (название сервера видно в
  тёмной теме), Android Picker — TextColor KkInk.
- **Проверка:** сборка всех проектов и Android-админки PASS, 94 unit-теста PASS,
  WPF-скриншот объединённой карточки проверен; Android-админка собрана.
- **Релиз v0.6.6:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.6`;
  ассеты GitHub, манифесты и сайт — 0.6.6.
- **Раскатка 0.6.6:** старый VPS `https://kiberkit.duckdns.org` — 0.6.6,
  417 правил, 25 пиров; новый VPS `http://77.221.137.215` — 0.6.6, 417 правил,
  0 пиров; локальные админка и Windows-клиент `0.6.6.0` (прокси 204).
  Android-админка 0.6.6 установлена на эмулятор и проверена (переключатель
  «РАЗРЕШИТЬ ИЗМЕНЕНИЯ», компактные закладки, объединённая карточка
  «КИБЕРКИТ СЕРВЕР: НАСТРОЙКИ И СОСТОЯНИЕ», без FATAL).

## 0.6.5 — админка: вертикальные закладки серверов, «Сервер» в таблицах, без общей кнопки

- **Сервер:** в разделе «Сервер» вертикальные закладки на каждый сервер и кнопка
  «+ Добавить сервер» (черновик сохраняется по «Сохранить»); в закладке — только
  относящиеся к серверу настройки (все поля, SSH/токен/описание, проверка SSH,
  install/update) и статус сервера. Обновление/автозагрузка админки остались
  общими вне закладок. Windows WPF + Android MAUI.
- **Клиенты:** в таблицах «Клиенты», «Заявки на регистрацию», «Отчёты» добавлено
  поле «Сервер» (`ServerName`); Refresh собирает данные со всех сохранённых
  серверов, действия (одобрить/отклонить/перевыпустить/отозвать/перенести)
  маршрутизируются на сервер выбранной строки; перенос — на `ServersForTransfer`.
- **Кнопка «Обновить»:** общая верхняя кнопка убрана в Windows и Android;
  остались/добавлены кнопки у карточек и разделов.
- **Проверка:** сборка Core/WPF/Android-клиента/Android-админки PASS, 94 unit-теста
  PASS (включая агрегацию серверов и добавление черновика в закладки); WPF-
  скриншоты разделов server/clients/check проверены.
- **Релиз v0.6.5:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.5`;
  ассеты GitHub, манифесты и сайт — 0.6.5.
- **Раскатка 0.6.5:** старый VPS `https://kiberkit.duckdns.org` — 0.6.5,
  417 правил, 25 пиров; новый VPS `http://77.221.137.215` — 0.6.5, 417 правил,
  0 пиров; локальные админка и Windows-клиент `0.6.5.0` (прокси 204).
  Android-админка 0.6.5 установлена на эмулятор и проверена: показывает
  вертикальные закладки серверов, «+ ДОБАВИТЬ СЕРВЕР», обновление работает,
  FATAL нет; WPF-админка снята в server/clients/check, раскладка закладок и
  формы проверена.

## 0.6.4 — Android E2E на эмуляторе: фикс VPN DNS (Private DNS/DoT)

- **Найдено на эмуляторе (Android 15/API35):** в `KkVpnService` DNS VPN были
  `1.1.1.1`/`8.8.8.8`; Android включал внутри туннеля Private DNS (DoT) на эти
  адреса, запросы шли IP-литералами мимо fake-ip и доменных правил, Chrome
  получал `ERR_CONNECTION_CLOSED`/`ERR_EMPTY_RESPONSE` (в логах mihomo —
  IP-only `Match/WARP` и ошибки IPv6). Прокси-порт mihomo при этом работал.
- **Фикс:** VPN DNS = внутренние адреса `10.8.2.2`/`10.8.2.3` (подсеть туннеля);
  DoT-валидация Private DNS не проходит, Android откатывается на plain DNS :53,
  который перехватывает `tun.dns-hijack any:53` mihomo; доменные правила снова
  работают. Проверено с Private DNS по умолчанию (`null`).
- **E2E на эмуляторе:** установлен подписанный APK, авто-enroll через intent
  extra `enroll`, одобрение на сервере (слот 24, `10.8.2.24`), `KkVpnService`
  поднял `tun0`, state `connected mihomo mihomo-mobile/2`, сервер показывает
  handshake и transfer. Chrome загрузил `example.com` (DIRECT/WARP), `claude.ai`
  и `chatgpt.com` (маршрут `ChatGPT-Швеция`/VPS). Тестовые клиенты/пиры
  отозваны и удалены (`peers=0` тестовых, у сервера 25 своих).
- **Релиз v0.6.4:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.4`;
  ассеты GitHub (win/setup/admin/server/android/aab/admin-android/SHA256SUMS),
  манифесты и сайт — 0.6.4.
- **Раскатка 0.6.4:** старый VPS `https://kiberkit.duckdns.org` — 0.6.4,
  417 правил, 25 пиров (тестовые `emu-063-test`/`emu-063-dns` отозваны и
  удалены из БД/wg0); новый чистый VPS `http://77.221.137.215` — 0.6.4,
  417 правил, 0 пиров; локально админка и Windows-клиент `0.6.4.0`, прокси
  7890 → 204. На эмуляторе (VM 101, Android 15/API35) установлен финальный
  APK 0.6.4: обновление поверх тестовой с сохранением профиля,
  `--ez autostart true` → `connected mihomo`, DNS `10.8.2.2/10.8.2.3`,
  Chrome `chatgpt.com` через `ChatGPT-Швеция`/VPS; после теста VPN остановлен,
  приложение 0.6.4 оставлено установленным, `private_dns_mode` возвращён в default.
- **По запросу (WARP llimonix.pw):** все `warp1..warp100.llimonix.pw` —
  NXDOMAIN, apex `llimonix.pw` без A/AAAA, `api.llimonix.pw` → 153.52.140.199
  (HTTP обрыв, TLS internal error); в профиль не добавлялись.
- Остаётся: персистентность rate-limit/аудита между рестартами сервера
  (счётчики в памяти).

## 0.6.3 — автоматическая установка AmneziaWG на чистом VPS

- **Деплой на чистый VPS:** `server/deploy_vps.sh` сам ставит `docker.io`/`caddy`
  из apt, собирает образ `amnezia-awg2` из закреплённого
  `amneziavpn/amneziawg-go@sha256:cbafc02b8373a83f428272db6d8001b37bc02e6211cbd8c0cb4e2e3759b12b72`
  (`server/amnezia/Dockerfile`, `start.sh`), генерирует `wg0.conf`
  (Jc=6/Jmin=10/Jmax=50/S1=70/S2=63/S3=56/S4=12/H1..H4=1..4 как в шаблоне),
  запускает `amnezia-wg` (host network, NET_ADMIN, SYS_MODULE, `/dev/net/tun`),
  ждёт готовности по публичному ключу, включает `net.ipv4.ip_forward` и
  iptables NAT/FORWARD. `KK_PUBLIC_URL` со схемой `http://` создаёт Caddy
  HTTP-site (тест по IP), для домена — обычный HTTPS. `KK_WARP_PRIVATE_KEY`/
  `KK_WARP_PUBLIC_KEY` пишутся в `config.json` (MASQUE для профилей),
  `KK_AWG_INSTALL=0` отключает автоустановку.
- **Проверка на чистом VPS (Ubuntu 24.04):** `sh deploy_vps.sh install` с нуля —
  `DEPLOY OK mode=install`, `amnezia=installed`, `caddy=created`; публичный API
  и health 200 (417 правил), approve → слот 6 / `10.8.2.6`, профиль с endpoint
  нового VPS:51821 и его server public key, `device_token` идемпотентен, отчёт
  активного клиента 200. E2E изолированным Windows-клиентом через новый VPS:
  handshake на сервере, `gstatic generate_204` через прокси 7899 → 204; после
  отзыва/очистки тестовых записей пиров 0; реальный клиент на 7890 не затронут.
- **Админка/деплой:** `ServerDeployService` нормализует LF и в `amnezia/*`;
  `config.example.json` дополнен `warp_private_key`/`warp_public_key`; README.
- **Релиз v0.6.3:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.3`.
- **Раскатка 0.6.3:** GitHub-ассеты (win/setup/admin/server/android/aab/
  admin-android/SHA256SUMS), манифесты и сайт — 0.6.3. Старый VPS
  (`https://kiberkit.duckdns.org`) обновлён `deploy_vps.sh update` до 0.6.3
  (417 правил, 25 пиров). Новый чистый VPS (Ubuntu 24.04, HTTP
  `http://77.221.137.215`) обновлён до 0.6.3, 417 правил, 0 пиров (тестовые
  записи/пиры удалены), `amnezia-wg` Up. Локально установлены админка и
  Windows-клиент `0.6.3.0` (прокси 7890 → 204). На новом VPS в
  `/root/.ssh/authorized_keys` добавлен ключ этой машины для автоматизации;
  пароль root не менялся (сменит пользователь).

## 0.6.2 — импорт пакета переноса на клиенте

- **Core:** `ClientTransferPackage`, `ClientControlUrl` (https/loopback, per-profile
  `configs/<name>/control-url.txt`), `ClientTransferImporter`: проверка schema/
  имени/профиля/device_token/public_key, сверка public_key с локальным
  `data/wg-private.key` (пакет только для того же клиента), установка профиля и
  токена через `ProfileInstaller` с `control_url`, пометка enrollment state
  `approved`; новый enroll без control_url очищает старый адрес.
- **Windows-клиент:** кнопка «ИМПОРТ ПАКЕТА ПЕРЕНОСА» в карточке профиля
  (OpenFileDialog, требует отключённый VPN), CLI `--import-transfer <json>`,
  EnrollmentClient пересоздаётся с `control_url` активного профиля.
- **Android-клиент:** кнопка/статус «Импорт пакета переноса» в настройках,
  выбор JSON через FilePicker, остановка активного VPN, обновление профиля,
  токена и `control_url`; EnrollmentClient использует `control_url` профиля.
- **Тесты:** `ClientTransferImporterTests` (валидный импорт, чужой ключ,
  http control_url, отсутствие локального ключа, сброс control-url при новом
  enroll); сборка всех проектов и unit-тесты PASS.
- **Релиз v0.6.2:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.2`.
- **Компоненты 0.6.2:** VPS обновлён `deploy_vps.sh` (`version=0.6.2`,
  `profile_rules=417`, `peers=25`); манифесты и сайт отдают 0.6.2; локально
  установлены админка `0.6.2.0` и Windows-клиент `0.6.2.0` (прокси 7890 → 204);
  E2E импорта переноса на изолированном `KK_CLIENT_ROOT` (`--import-transfer` +
  `--screenshot`): exit 0, профиль/токен/`control-url.txt` записаны, enrollment
  `approved`, скриншот создан; временный каталог с копией ключа удалён.

## 0.6.1 — остаточные пункты review (безопасность сервера, TTL, стабильность)

- **Сервер:** per-IP лимит частоты (`rate_limit_per_minute=120`,
  `rate_limit_register_per_minute=12`; request/poll/state/report/admin-report → 429),
  истечение pending-заявок по `expires` (`status=expired`, approve → 409, очистка
  при записи/админ-запросах), идемпотентная выдача `device_token` при повторном GET,
  отчёты принимаются только от активного клиента или валидной pending-заявки
  (отозванные/отклонённые → 401, client-link → только активный), хранение отчётов
  до 5000 записей. Проверено live-тестами на VPS (rate 12×400→429, TTL expired/409,
  idempotent token, active report 200, revoked 401, pending link 403).
- **Клиенты:** `ResourceRuleApplier` — static `ApplyGate` (SemaphoreSlim), уникальные
  `.tmp`, retry `File.Move`; `MihomoProcess` — очистка процесса/pid при ошибке или
  отмене, kill дерева orphan-процессов с ожиданием/Dispose, безопасное чтение pid;
  Android `KkVpnService` — сериализация start/stop через generation/CTS и tunnel
  gate, `startForeground` до раннего возврата, volatile `CurrentState`; обработка
  статусов `expired`/`rejected` в опросе заявки (Windows/Android) с остановкой
  опроса; миграция старых записей автозапуска на актуальное имя и путь.
- **Тесты:** добавлен `ResourceRuleApplierTests` (конкурентная запись правил без
  temp-файлов); сборка всех проектов и 87 unit-тестов PASS.
- **Релиз v0.6.1:** `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.1`;
  ассеты GitHub (win/admin/setup/server/android/aab/admin-android/SHA256SUMS),
  манифесты обновлены на 0.6.1.
- **Компоненты 0.6.1:** VPS обновлён через `deploy_vps.sh` (`version=0.6.1`,
  `profile_rules=417`, `peers=25`); локальная админка Windows 0.6.1 запущена;
  Windows-клиент обновлён установщиком из 0.5.19 (старая папка `KiberkitMini`):
  данные `%APPDATA%\Kiberkit\Mini` мигрированы в `%APPDATA%\Kiberkit\Client`,
  автозапуск переписан на `Kiberkit` с путём новой установки, порт 7890 слушается
  (mihomo из `Programs\Kiberkit\core`, gstatic generate_204 = 204); старые
  каталоги/ярлыки/установка `KiberkitMini` удалены; легаси-артефакты репозитория
  (`mini/`, `artifacts/mini*`) удалены, аудит-скрипты переименованы.
- Осталось (см. `docs/REVIEW-20261216.md`): автоматическая установка AmneziaWG на
  «чистом» VPS, ручной E2E Android-клиента на устройстве/эмуляторе.

## 0.6.0 — review, MVVM, мультисерверность, SSH-деплой

- Релиз **v0.6.0**: `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.6.0`.
- **Review:** `docs/REVIEW-20261216.md`; исправлены SSRF/активный токен отчётов,
  `TEMPLATE_LOCK`, идемпотентный revoke, HTTPS-ограничение `AdminApiClient`,
  UTF-8 SSH, бэкап/откат ключа при регистрации, путь `device-token.txt` в
  Android-клиенте, статус подключения WPF, временный файл/сравнение версий в
  `UpdateService`, валидация `RemoteDir`, timeout/отмена SSH-команд.
- **MVVM:** `Kiberkit.Core/Mvvm` (ObservableObject/RelayCommand/AsyncRelayCommand);
  Киберкит Админ Windows и Android на общем `AdminMainViewModel`; Windows-клиент —
  `ClientMainViewModel` + платформенные сервисы, Android-клиент —
  `ClientMainViewModel` + `IClientPlatform`/`AndroidClientPlatform`; XAML/MAUI
  на привязках, code-behind — окно/трей/диалоги/платформенные обёртки.
- **Мультисерверность:** `ServerProfile`/`ServerRegistryStore` (`servers.json`,
  миграция старых настроек), выбор активного сервера в Windows/Android админке;
  серверные `GET /api/v2/admin/clients/<id>/export`,
  `POST /api/v2/admin/clients/import`, `kkctl status|export|import`; перенос
  клиента между серверами с отзывом исходного и пакетом в `transfers/`
  (профиль/токен/control_url/слот); шаблон поддерживает
  `__KK_ENDPOINT_HOST__`/`__KK_ENDPOINT_PORT__`.
- **Развёртывание/обновление:** `ServerDeployService` (SSH/SCP, `RemoteDir`,
  `accept-new`, SHA-256 пакета `/updates/server/latest.json`), кнопки
  «ПРОВЕРИТЬ SSH»/«УСТАНОВИТЬ / ОБНОВИТЬ СЕРВЕР» в админке;
  `server/deploy_vps.sh` (install/update, зависимости, бэкап/откат, unit,
  config/endpoint/public_url, Caddy `/api/v2/*`, health-check);
  `server/merge_template.py` (только секция `rules:`).
- **Бренд:** удалены старые легаси-каталоги/скрипты/доки старого названия; активные
  тексты и интерфейс — «Киберкит / Киберкит Админ / Киберкит Сервер»; каталог
  данных клиента `%APPDATA%\Kiberkit\Client` с миграцией старого.
- **Проверки:** сборка всех проектов и 86 тестов PASS; CI windows/android/
  admin-android PASS; на VPS проверены status (0.5.19→0.6.0), export/import/
  revoke, SSRF 400, клиентский отчёт; сервер обновлён и health-check пройден.
- Остаточные пункты review (rate-limit/TTL, lock `ResourceRuleApplier`,
  `MihomoProcess`, Android VpnService race) — в `docs/REVIEW-20261216.md`.

## 0.5.19 — таблицы админки, плейсхолдер, кодировка

- Релиз **v0.5.19**: `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.5.19`;
  манифесты и файлы на сайте обновлены (Windows, Android, Админ Win/Android, Сервер).
- Киберкит Админ (Windows): исправлена кодировка вывода control API (UTF-8 в
  `ProcessCommandRunner`) — русские имена/статусы в таблицах читаемы; все таблицы
  авто-подгоняют ширину колонок по тексту ячеек/заголовков и имеют общую ширину
  по наибольшей таблице (без горизонтальной прокрутки в пределах окна);
  в «ПРОВЕРКЕ ССЫЛОК» поле URL с серым плейсхолдером «Вставьте сюда
  неработающую ссылку»; тексты «Киберкит Админ».
- Windows-клиент: у подсказки «Вставьте сюда неработающую ссылку» добавлен
  пробел в конце.
- Версия поднята до 0.5.19/519 для всех компонентов; CI windows/android/
  admin-android PASS; админка 0.5.19 установлена локально, проверены скриншоты,
  UTF-8 тексты таблиц и одинаковая ширина таблиц (950 px при 125% масштабе).
- Автоодобрение заявок `2026-12-15T23:59:59+07:00` истекло — новые заявки
  снова требуют одобрения в Киберкит Админ.

## 0.5.18 — единый Киберкит на сайте (без Kiberkit)

- Релиз **v0.5.18**: `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.5.18`.
- Сайт `https://kiberkit.duckdns.org/` — только новые компоненты: **Киберкит**
  (Windows `kiberkit-setup.exe` / `kiberkit-win.zip`, Android
  `kiberkit-android.apk`), **Киберкит Админ** (`kiberkit-admin-win.zip`),
  **Киберкит Сервер** (`kiberkit-server.zip`). Раздача с VPS:
  `/downloads/`, манифесты `/updates/{windows,android,admin,server}/latest.json`
  и общий `/latest.json`, правила `/rules/` (19 файлов), инструкция `/guide.md`.
- Старые 3.10.86 и 0.1.4 убраны с сайта (404), их архивы, `latest.json`
  старого формата и `latest-Kiberkit.json` больше не раздаются. Для уже
  установленных 0.5.x оставлены копии `/Kiberkit/rules/*` и `/Kiberkit/updates/*`.
  Legacy `kit-api` (`/api/*`, `/p/*`, профили, `/opt/kit-*`) не тронут —
  старые профили и клиенты продолжают работать.
- Код: URL обновлений клиентов/админки → `/updates/...`; шаблон профиля
  `profile.full.template.yaml` → `/rules/...`; в админке раздел
  «КИБЕРКИТ СЕРВЕР»; артефакты Windows переименованы (`kiberkit-win.zip`,
  `kiberkit-setup.exe`, установщик `installer/kiberkit.iss`, каталог
  `Programs\Kiberkit`), добавлен `kiberkit-server.zip`.
- Проверки: VM-сборка и 82 теста PASS; CI windows/android PASS; хэши
  `/downloads/*` совпадают с манифестами; `/`, `/latest.json`, `/updates/*`,
  `/rules/*` = 200; старые архивы и манифесты = 404; `/api/profile` = 401
  (legacy API жив). Админка 0.5.18 установлена локально.
- **Дизайн Windows-админки 16.12**: меню «СЕРВЕР / КЛИЕНТЫ / ДИАГНОСТИКА»;
  в «КЛИЕНТЫ» перенесены карточки «КЛИЕНТЫ», «ЗАЯВКИ НА РЕГИСТРАЦИЮ» и
  «ОТЧЁТЫ» (отдельные разделы «ЗАЯВКИ» и «ОТЧЁТЫ» удалены); «Киберкит Админ»
  в интерфейсе и текстах (автозагрузка, обновление, заголовок/трей/диалоги);
  под «РАЗРЕШИТЬ ИЗМЕНЕНИЯ» — «вкл» зелёным / «выкл» красным; статус сервера
  «ДОСТУПЕН»/«НЕДОСТУПЕН» заглавными. Сборка/установка 0.5.18, проверено
  скриншотами и UI Automation.
- **Слоты 15.12**: `allowed_slots` расширены до 1–100, `reserved_slots`
  = 1–5, 25, 26 (админ/тесты; слот 2 = адрес сервера 10.8.2.2, вручную не
  выдаётся). Слоты 1, 3, 4, 5 физически заняты живыми старыми пирами
  (есть handshake), поэтому первыми свободными админскими слотами стали
  25 и 26: `paul-pc` (Windows) переведён 24→25 (`10.8.2.25`), `redminote8pro`
  (Android) 23→26 (`10.8.2.26`); `wg0.conf`, live `awg`, БД и `profile` на
  сервере обновлены (бэкапы `*.bak-slot-move-20261215-071420`). Локальный
  Windows-профиль и runtime обновлены, клиент перезапущен, `opencode.ai`
  через VPS = 200. Для Android нужно нажать «ПРОВЕРИТЬ» в карточке профиля
  (клиент переустановит профиль с новым IP) и переподключить VPN.
  `/api/v2/admin/clients` показывает зарезервированные слоты 1–5 без
  активного клиента как «занято» (1,3,4,5 — «РЕЗЕРВ (админ/тесты)», 2 — «СЕРВЕР»).
- **Фикс 15.12 (автоодобрение + Windows 0.5.18)**: `POST /api/v2/request`
  теперь всегда отвечает `status: pending` (+ `auto_approved: true`), даже
  если заявка уже одобрена на сервере — клиент опрашивает GET и получает
  профиль/токен; иначе Windows-клиент сохранял статус `approved` из POST и
  `PollEnrollmentAsync` не опрашивал сервер. В исходнике Windows также
  исправлено: опрос идёт, если профиль ещё не найден. Дубли `fishermini`
  (слоты 23,24,27,28,29) отозваны; проверено: POST→pending, GET→approved с
  профилем и device_token, слот 23, тестовый клиент отозван.
- **Автоодобрение заявок на 15.12**: `auto_approve_until` =
  `2026-12-15T23:59:59+07:00`; `POST /api/v2/request` сразу одобряет заявку
  (пир + профиль + токен), клиент получает профиль при опросе; после срока
  автоматически возвращается ручное одобрение. Проверено тестовой заявкой
  (слот 25, профиль и токен получены, клиент отозван для очистки).
- **Киберкит Админ для Android** (`src/Kiberkit.Admin.Android`, `org.kiberkit.admin`):
  MAUI-приложение с тем же стилем; подключение по HTTPS к `/api/v2/admin/*`
  с токеном (SecureStorage), карточки «Киберкит Сервер» (статус, peers,
  автоодобрение), «Заявки» (одобрить/отклонить), «Клиенты» (отозвать),
  «Отчёты», «Проверка ссылок». Серверный `AdminApiClient` и `GET
  /api/v2/admin/status` добавлены в ядро; Caddy публикует `/api/v2/admin/*`
  с проверкой `X-Admin-Token`. APK 0.5.18 подписан, выложен в
  `/downloads/kiberkit-admin-android.apk` (sha256 `50b5f747…c819`),
  GitHub-релиз v0.5.18 и манифест `/updates/admin-android/latest.json`;
  проверен на эмуляторе Android 15: подключение, статус, заявки, отчёты,
  проверка ссылок `opencode.ai` → VPS-правило существует.

## 0.5.17 — проверка ссылок и рабочий маршрут

- Релиз **v0.5.17**: `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.5.17`
  (Windows/Android/Admin, манифесты обновлены на сайте).
- Сервер: `POST /api/v2/report` (`route=client-link`) и `POST /api/v2/admin/report`
  (через `kkctl.py report <b64url> [<b64probes>]`) проверяют ссылку с VPS и по
  пробам direct/proxy/warp выбирают рабочий путь: DIRECT → VPS → WARP →
  текущий; при пути DIRECT/VPS/WARP правило `DOMAIN-SUFFIX,<host>,<group>`
  вносится в `/opt/kiberkit-control/profile.full.template.yaml` (бэкап
  `.bak-rule-*`); ответ и отчёт содержат `route`, `rule`, `rule_status`,
  `server_check`. Обновление сервера выложено на VPS и проверено.
- Админка: «ДИАГНОСТИКА» → «ПРОВЕРКА ССЫЛОК» — одно поле и одна кнопка
  «ПРОВЕРИТЬ»; локальные пробы (напрямую, через кит, WARP через API mihomo) +
  проверка с VPS; найденное правило вносится в `rules/base.yaml`,
  `server/profile.full.template.yaml`, живой профиль и `runtime.yaml`, mihomo
  перезагружается через API `PUT /configs?force=true`.
- Windows: карточка «ПРОВЕРКА ССЫЛОК», одна кнопка «ПРОВЕРИТЬ»; клиент шлёт
  пробы direct/proxy, показывает результат `route` и вносит правило в живой
  профиль/runtime с перезагрузкой кита. Android: карточка «Проверка ссылок»,
  кнопка «ПРОВЕРИТЬ», показывает результат сервера.
- Проверки: VM-сборка всех проектов PASS, 80 тестов PASS; E2E админки
  (`--screenshot` + UI Automation на `https://example.com/`): DIRECT, правило
  добавлено во все списки, mihomo перезагружен, отчёт сохранён; тестовые
  правила и отчёты удалены.

## Текущее состояние (handoff)

- Релиз **v0.5.16**: `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.5.16`;
  репозиторий публичный, README и GPL-3.0 на месте.
- **Админка (WPF) 0.5.16**: в стиле клиента — тёмная палитра и шрифты,
  заголовок «KIBERKIT vX / ADMIN» (без `// X`), разделы слева по центру,
  тёмные кнопки без `[+]`, активный синий; меню: СЕРВЕР (первый),
  ЗАЯВКИ, КЛИЕНТЫ, ОТЧЁТЫ, ДИАГНОСТИКА; «Обзор» убран, в «Сервере»
  зелёный статус «доступен» (12, как меню) и карточки «ОБНОВЛЕНИЕ»,
  «АВТОЗАГРУЗКА» (запуск админки при старте Windows скрыто в трее,
  `--tray`); обновление админки — манифест
  `/Kiberkit/updates/admin/latest.json`, подтверждение, SHA256, помощник и
  перезапуск; «Проверка» → «ДИАГНОСТИКА» / «ОТПРАВКА ССЫЛОК»; таблицы:
  строки 24, контент по центру, заголовки 26; в заголовке каждой
  карточки — серая кнопка «ОБНОВИТЬ»; все разделы сворачиваются `[+]/[-]`;
  иконка `assets/kit-admin.ico` (рыба + красная A); значок в трее,
  закрытие окна скрывает админку в трей; меню трея «Открыть / Скрыть /
  Выход», одиночный левый клик открывает меню.
- **Windows 0.5.16**: окно 440×480; слева — «ПОДКЛЮЧЕНИЕ / ПРОФИЛЬ /
  НАСТРОЙКИ / ДИАГНОСТИКА»; «Подключение» вынесено в отдельную страницу
  и открывается по умолчанию; в «Настройках» остались автозапуск,
  состояние и обновление; раздел регистрации переименован в
  «РЕГИСТРАЦИЯ НА СЕРВЕРЕ»; карточки сворачиваются по клику на всю строку;
  статус-точка «Подключено/Отключено»; системный прокси ставится при
  подключении и снимается при отключении/выходе; апдейтер с прогресс-баром;
  «Отправка ссылок» в «Диагностике»; одиночный левый клик по значку в трее
  открывает меню через нативный путь WinForms; «Kiberkit» убрано из
  заголовка окна, трея и установщика (KIBERKIT / Kiberkit).
- **Android 0.5.16**: тёмная карточная тема; строка заголовка — слева
  «KIBERKIT vX», справа точка и статус «Подключено/Отключено»;
  под ней — большой контурный индикатор питания (Ø~140dp): синее кольцо
  «Отключено», оранжевое «подключение», зелёное «Подключено», пунктирное
  внешнее кольцо, иконка питания внутри; один тап подключает, повторный
  отключает; ниже — только подсказка. Карточка «НАСТРОЙКИ» (сворачивается):
  свитч «Автозагрузка», «ОТКРЫТЬ НАСТРОЙКИ VPN», «Отправка ссылок»
  (URL → `POST /api/v2/report` с токеном устройства). Автозагрузка при
  включении стартует кит после ребута через свой boot-receiver (системный
  always-on не нужен), по умолчанию выключена. Системные «Всегда включённый
  VPN» и «Блокировать соединения без VPN» — выключены; первое подключение —
  обычный системный запрос согласия VPN. Пустой список приложений =
  трафик мимо VPN, туннель не создаётся; снятие последней галочки
  отключает кит. В allowlist считаются только установленные приложения.
  На первом запуске автоматически отмечаются установленные приложения из
  каталога сервисов VPS (ChatGPT, Gemini, Claude, Perplexity, DeepSeek,
  X/Grok, YouTube, YouTube Music, Telegram, Discord, TikTok, Netflix,
  Instagram, Facebook, WhatsApp, Messenger, Proton, Tuta, Speedtest,
  Spotify, Twitch, Reddit, LinkedIn, Zoom, Duolingo, PayPal, Epic, Roblox,
  Chrome, Firefox); Яндекс Браузер по умолчанию не отмечается, кнопки
  подбора нет. Браузер ищется напрямую через `GetApplicationInfo`
  (queries `com.yandex.browser`, включая disabled) и не отмечен.
  Напоминание о переподключении — вверху списка приложений, «ВПН»
  заменено на «VPN». Под свитчем автозагрузки — подсказка и кнопка
  «ОТКРЫТЬ НАСТРОЙКИ АВТОЗАПУСКА» (MIUI autostart, иначе app info);
  boot-receiver экспортирован, ошибки FGS перехвачены. Разделы
  «РЕГИСТРАЦИЯ НА СЕРВЕРЕ» и «ПРИЛОЖЕНИЯ ЧЕРЕЗ VPN»; под кнопкой
  отправки ссылки нет пустой черты. Сплэш: логотип + KIBERKIT (кегль как у заголовка),
  кремовый фон и навбар без белой полосы; adaptive-иконка — логотип
  70% на прозрачном фоне, маска не обрезает.
  Карточки «Регистрация / Обновление / Приложения»; «Приложения» — все
  установленные приложения с запуском (queries MAIN/LAUNCHER), отмеченные
  идут через VPN; апдейтер с прогрессом, уникальным именем APK и защитой
  от повторного нажатия. Отключение надёжно снимает туннель, в т.ч. при
  остановке во время установки соединения. Проверено на эмуляторе:
  автозагрузка вкл/выкл после ребута, пустой список, автодисконнект,
  каталог автогалочек (Chrome/Google/YouTube/YouTube Music).
- Пилот: Redmi Note 8 Pro (слот 23, `10.8.2.23`) и ПК владельца
  (слот 24, `10.8.2.24`). YouTube/Telegram идут через VPS; Speedtest и
  российские приложения — напрямую, если не отмечены в allowlist.
- **Аудит маршрутов 14.12.2026**: 2020 доменов правил/списков, direct vs
  proxy; отчёт `docs/ROUTING-AUDIT-20261214.md`, сырые данные
  `artifacts/Kiberkit_route_audit.csv`. Вывод: DIRECT для RU-списков, VPS для
  YouTube/Telegram/AI, WARP для остального — текущие правила совпадают
  с замерами, менять не нужно. Списки содержат мёртвые домены (whitelist
  35%, geoblock 18%) — почистить отдельной задачей.
- Версии синхронизированы: `Version`/`VersionCode` в
  `Directory.Build.props`; Android `ApplicationDisplayVersion` берёт
  `$(Version)`.
- Апдейтеры используют манифесты **на сайте кита**:
  `https://kiberkit.duckdns.org/Kiberkit/updates/windows/latest.json` и
  `.../android/latest.json` (без CDN-кэша, домен идёт DIRECT).
  GitHub raw не использовать: отдаёт закэшированный манифест.
- TODO:
  - Windows: убрать обязательное подтверждение обновления (следующий шаг).
  - Play App Signing/политика ротации keystore; бэкап `C:\Users\Paul\.kiberkit`.
  - GitHub issue OpenCode #67933: воспроизвести, снять скриншот,
    ответить в issue (напоминание 15.12 12:00).
  - Android на телефоне обновить до 0.4.4.
  - Миграция клиентов вручную — `docs/CLIENT-MIGRATION.md`.

## История (ниже — старые этапы)

- Windows 0.2.2 (14.12.2026): новый UI — меню только «Регистрация» и
  «Диагностика», главная «Подключение» по умолчанию (возврат по клику на
  заголовок), профиль в «Регистрации», настройки на главной, блоки
  сворачиваются по [+].
- Android 0.2.2 (14.12.2026): вкладка «Через VPN» — галочками отмечаются
  приложения, которым нужен VPN (по умолчанию ChatGPT, Gemini, Google,
  YouTube, Telegram, Chrome/Firefox); остальные идут напрямую. Внутри
  отмеченных маршрут решают правила профиля.
- Windows 0.2.5 (14.12.2026): карточка «ОБНОВЛЕНИЕ» вынесена на главную
  и видна; все блоки свёрнуты по [+]; внизу цветной индикатор
  «VPN подключён/отключён»; автоподключение при старте; Telegram через
  VPS (WARP на ПК не тянет). Установлено на ПК принудительно,
  YouTube 200, api.telegram.org 302.
- Android 0.2.5 (14.12.2026): нижние вкладки вместо широкой шторки;
  «Настройка приложений» — «Приложения через ВПН», только установленные
  пользовательские приложения (системные службы отфильтрованы), галочки
  по умолчанию, можно снять.
- Windows 0.1.9: обновление 0.1.8→0.1.9 проверено на живом ПК
  (подтверждение вручную), статус после проверки — «готово»,
  «обновлений нет»; VPN 7890, gstatic 204.
- Дальше: Windows-приёмка (`docs/WINDOWS-ACCEPTANCE.md`: установка,
  self-test, обновление/откат — пройдены; остались трей/автозапуск и
  манифест обновлений), затем Android; Play App Signing, подпись
  установщика (SignPath).
- Ограничение MIUI: adb-нажатия и установка APK требуют Mi-аккаунта;
  обновления на телефоне ставятся вручную из «Загрузок».

## Актуальный статус 10.12.2026 — Киберкит

- Киберкит разделён на клиент **Киберкит 0.2.0**, локальную админку и серверный
  control plane (`/opt/kiberkit-control`, `kit-control.service`).
- Пилот client4: **PASS**. Peer `10.8.2.98` активен, старый `10.8.2.4`
  простаивает и сохранён как откат; после перезагрузки всё работает.
- Полный профиль маршрутизации: **PASS** (VPS + WARP, AI/RU/YouTube/
  Telegram, 19 rule-provider'ов на `kiberkit.duckdns.org/Kiberkit/rules/`).
- Основной канал Kiberkit пока 0.1.4; пилотный 0.2.0 — отдельно.
- Миграция остальных клиентов отложена по решению владельца.
- Публикация на GitHub: чек-лист `docs/GITHUB-PUBLISHING.md`
  (P0 — секреты/лицензии/scope/README, затем CI и релиз).
- Варианты EXE: `docs/EXE-OPTIONS.md` (рекомендован C# WinForms .NET 10;
  пока не начинаем).
- Android/APK: `docs/ANDROID-APK-OPTIONS.md` (отдельный клиент,
  не альтернатива Windows-EXE; пока не начинаем).
- Единый проект Windows + Android + сервер:
  `docs/MULTIPLATFORM-PROJECT.md` (monorepo native; рекомендация).
- Установка под попытку WPF + MAUI: `docs/SETUP-WPF-MAUI.md`.
- VM server2025 (12.12.2026): VS 2026, .NET 11, MAUI, Android SDK 36,
  JDK 21, Go/gomobile установлены.
- Фаза 0 WPF+MAUI (12.12.2026): solution `Kiberkit.sln` — Core,
  Core.Windows, Core.Android, Windows.Wpf, Admin.Wpf, Android.Maui,
  Tests; **все 7 проектов собираются на VM** (net11.0 / net11.0-windows /
  net11.0-android). Синхронизация host↔VM — `tools/sync-vm.ps1`
  (zip через WinRM), сборка на VM — `tools/vm-build.ps1`.
- Фаза 1 Core (12.12.2026): settings.json, API v2 enrollment
  (request/status/state/report), профиль v2 и `__KK_LOCAL_KEY__`,
  установка профиля с бэкапом и features.json, HTTP/DNS-диагностика,
  `EnrollmentService`. **33 xUnit-теста, 0 падений** на VM.
  Генерация WG-ключей отложена до Core.Windows/Core.Android.
- Фаза 2 WPF-админка (13.12.2026): `Kiberkit.Core.Admin` (settings,
  kkctl по SSH, статус VPS), тема `DESIGN.md`, оболочка с 6 разделами,
  обзор, заявки (approve/reject/reprofile), клиенты (revoke), сервер,
  отчёты control API, проверка URL через прокси/напрямую.
  Опасные действия — за гейтом «Разрешить изменения» + подтверждение.
  Проверено снимком окна на VM; боевая проверка на VPS — после настройки
  SSH-ключа и `%APPDATA%\Kiberkit\Admin\settings.json`.
- Фаза 3 WPF-Киберкит (13.12.2026): Core — `RuntimeConfig` (порты, секрет,
  вырезание TUN и листенеров, подстановка ключа), `SecretStore`;
  Core.Windows — `WinInetProxy` (бэкап/восстановление системного прокси),
  `Autostart`, `MihomoProcess` (pid, ротация логов, ожидание API и портов),
  ACL ключа через icacls. WPF-Киберкит: профиль, connect/disconnect, состояние,
  автозапуск, логи, диагностика, настройки; тема DESIGN, снимок окна
  проверен. Боевой self-test на VM (13.12.2026): mihomo v1.19.34,
  gstatic 204, deepl 200 через VPS, handshake на сервере (endpoint,
  трафик растёт), системный прокси set/reset, core stopped — PASS.
  Тестовый клиент `kk-wpf-test` (слот 22) — `docs/TEST-CLIENT.md`.
  WARP/MASQUE на этой VM нестабилен, поэтому runtime добавляет
  `kiberkit.duckdns.org → DIRECT` для загрузки rule-provider'ов.
  WireGuard-ключи генерируются в C# (BouncyCastle X25519, тест-вектор
  RFC 7748); в Киберкит есть вкладка «Регистрация»: заявка, опрос статуса,
  установка профиля с бэкапом.
- Апдейтер Киберкит (13.12.2026): `UpdateService` (манифест, сравнение версий,
  скачивание с SHA256, только https/loopback), `UpdateApplier` (бэкап,
  замена, откат, защита configs/data/logs/backups/settings/core).
  Self-update: helper из `%TEMP%`, ждёт PID, применяет и перезапускает.
  UI: «Проверить» / «Обновить» в настройках. Манифест
  `https://kiberkit.duckdns.org/Kiberkit/wpf/latest.json` ещё не опубликован.
- Фаза 4 Android (13.12.2026): собран AmneziaWG AAR
  (`android/awg-mobile`: amneziawg-go v3 + gomobile, arm64 + x86_64,
  5.7 МБ) — ядро для VpnService. Сборка — `build-aar.ps1` на VM
  (NDK через junction `C:\AndroidSdk` без пробелов).
- Фаза 4 VpnService (13.12.2026): **рабочий Android-клиент** на
  mihomo v1.19.34 (gomobile AAR, `tun.file-descriptor`): VpnService
  foreground, `tun0`, полный профиль, rules/providers, AmneziaWG к VPS
  (handshake и трафик на сервере), WARP (ipify = Cloudflare).
  Патч mihomo отключает чтение `packages.xml`. APK ~124 МБ.
  Параметры подключения сохраняются для always-on; статус — через
  `files/vpn/state.txt`. Enrollment — в самом приложении (ключ,
  заявка, опрос, установка профиля); тестовый клиент `kk-android-test`
  на слоте 21. Release: targetSdk 36, keystore и подписанные APK/AAB
  (`tools/vm-publish-release.ps1`); release APK проверен на `kk-ui`.
  Always-on/kill switch проверены перезагрузкой (VPN поднялся сам).
  Детали — `docs/ANDROID-AWG-INTEGRATION.md`, `docs/RELEASE-SIGNING.md`.
- Android 0.1.1 (13.12.2026): пилот на Redmi Note 8 Pro (MIUI 12) —
  enrollment (слот 23), VPN, always-on после перезагрузки; исправлен
  статус UI после boot (опрос состояния), поставлен китовый логотип
  из `assets/kit-logo.png`, версия видна в приложении. Kill switch —
  системный, MIUI включает его только вместе с always-on.
  Детали — `docs/ANDROID-PILOT.md`.
- Фаза 5 CI (13.12.2026): подготовлены `windows.yml` (тесты, WPF
  publish, zip + SHA256) и `android.yml` (AAR из GitHub Release
  `android-core-v1`, signed APK/AAB, секреты). Скрипт публикации ядра —
  `tools/publish-core-release.ps1`; YAML и PS-синтаксис проверены.
  Первый прогон: windows run 49095964954 — success; android
  run 49095965289 — success (15m17s, с проверкой подписи APK).
  Репозиторий
  `gpaulnsk/kiberkit` (private, `main` + `feat/wpf-maui`), core release
  `android-core-v1`, секреты подписи. Release `v0.1.0` (pre-release) с
  Android APK/AAB и Windows zip:
  https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.0
  После релиза исправлен формат SHA256SUMS и добавлена проверка
  подписи APK в CI. Детали — `docs/CI.md`.
  Windows-ядро: Release `mihomo-win-v1` (mihomo v1.19.34, собран из
  официального исходника: Go 1.27.5, `with_gvisor`, `BUILD.txt` + GPL),
  `windows.yml` скачивает его и кладёт в `core\` zip; run 49100291209 —
  success. Windows теперь self-contained (win-x64) и с per-user
  установщиком Inno Setup (`installer\Kiberkit.iss`): run
  49101615301 — success; установка/self-test/удаление на VM — PASS
  (269 файлов, 178 МБ, deepl 200, данные в `%APPDATA%` сохраняются).
  Распакованный релизный zip проверен self-test'ом на VM —
  PASS. Обёртка `android/awg-mobile` (amneziawg-go) не используется.
- Android-конвейер (13.12.2026): Release APK (29.7 МБ) собран на server2025
  (`tools/vm-publish-apk.ps1`), установлен на `kk-atd` (VM 101), MainActivity
  запустилась за 1 с, процесс жив, `FATAL`/`AndroidRuntime` в logcat нет.
  ATD не отдаёт картинку (`screencap` чёрный) — он только для
  функциональных прогонов; для визуала поднят AVD `kk-ui`
  (`android-35;google_apis`, 4 cores / 3 ГБ, `-gpu swiftshader_indirect`),
  MAUI-экран снят и проверен. Канонический SDK — `/opt/android-sdk`;
  дубль в `~` удалён.
- Android-эмулятор (12.12.2026): в Windows VM непригоден (nested WHPX,
  загрузка 7–15+ минут). Поднята Linux VM 101 `kk-android` (192.168.1.110)
  с KVM: ATD API 35 грузится **30 с**, из snapshot — **4 с**. Основной
  эмулятор — Linux VM; сборка APK остаётся на server2025, установка —
  `adb install` в Linux VM.
- План разработки и handoff: `docs/DEV-PLAN-WPF-MAUI.md`.
- Подробности и следующие шаги: `docs/Kiberkit-SPLIT-HANDOFF.md`,
  `docs/Kiberkit-PILOT-CLIENT4.md`.

## Цель

Проект из `C:\Temp\!Test opencode` скопирован в `C:\Temp\!OpenCode-Киберпортал`
(старая папка не изменяется). Задача: расширить раздачу до **20 клиентов**,
внести изменения на VPS и применить их в работе (live-пиры, рестарт Xray).

## Состояние: ВЫПОЛНЕНО, проверки PASS

| Что | Было | Стало |
|-----|------|-------|
| WireGuard (AmneziaWG) клиенты | 9 (слоты 3–11) | **20 (слоты 3–22)** |
| Xray VLESS+REALITY клиенты | 10 (UUID 1–10) | **20 (UUID 1–20)** |
| Пиры на VPS | 11 (1, 3–12) | **21 (1, 3–22)** |
| PSK у пиров | 0 | **0** (все `(none)`) |
| `xray-reality` | 10 UUID | **20 UUID, перезапущен** |

## Что сделано на VPS (46.226.165.226)

1. Бэкапы перед изменениями:
   - `/opt/amnezia/wg0.conf.bak-<timestamp>`
   - `/opt/xray-reality/config.json.bak-<timestamp>`
   - `/opt/xray-reality/clients.txt.bak-<timestamp>`
2. WireGuard: слоты 13–22 созданы через `/opt/add_wg_client.sh` (без PSK),
   применены live через `awg set` — рестарт контейнера не требовался.
   Слот 12 (бывший тестовый) переиспользован как клиент 12 — ключи сохранены.
3. Xray: сгенерированы 10 UUID (11–20), записаны в `config.json` и `clients.txt`,
   проверка `docker exec xray-reality xray -test -c /etc/xray/config.json` = OK,
   затем `docker restart xray-reality`; порт 8443 слушает.
4. Клиентские yaml для Xray перезаписаны и на сервере (`/opt/xray-reality/clients/`).

## Что сделано локально

- `kiberkit\configs\client12 … client22` — новые папки профилей (шаблон client11,
  заменены только `ip:` и `private-key:`); всего 20 папок `client3..client22`.
- `client-configs\client1.yaml … client20.yaml` — перегенерированы, заголовки
  `(of 20)`; у всех валидные `vless://`-ссылки.
- В 20 kit-профилей добавлен Xray-узел (`Xray_REALITY_1…20`, WG clientN ↔
  Xray N-2) как fallback в группе `ChatGPT-Швеция`; по умолчанию WG.
  `dist\client-updates` пересобран.
- `SECRETS.local.md` — таблица слотов 12–22 (private + public), файл в gitignore.
- `tools\provision_clients.py` — идемпотентный провижининг WG+Xray и проверка.
- `tools\test_xray_client.py` — локальный E2E одного Xray-клиента.
- `CLIENTS.md`, `kiberkit\README.md`, `AGENTS.md` — числа и таблица обновлены.
- `setup_xray.sh` — NCLIENTS=20 + защита от повторного запуска на живой сервер.

## Проверки (фактические)

```
python tools\provision_clients.py --verify-only
  WG peers on server: 21; missing slots: none
  peers with PSK: 0
  key pairs verified: 20/20; mismatched: none
  Xray local configs: 20
  RESULT: PASS

python tools\test_xray_client.py
  https://api.ipify.org            -> 200
  https://www.google.com/generate_204 -> 204
  exit IP: 46.226.165.226
```

- Все 20 профилей WG парсятся YAML-парсером; IP и private-key уникальны,
  публичные ключи сверены с сервером (20/20).
- WireGuard E2E: Portal WG 3.0.7 + `client22` при выключенном WARP — handshake,
  TCP `10.8.2.2:8443` и ping 3/3 PASS (подробно ниже). Слот 12 ранее подтверждён
  в песочнице.

## Важные ограничения

- Слот 2 (`10.8.2.2`) — адрес сервера, клиентам НЕ выдаётся.
- Один слот = одно устройство (WireGuard держит один endpoint).
- Приватные ключи — только в `SECRETS.local.md` и папках конфигов (gitignore).
- Старые клиентские конфиги с `preshared-key` не подключатся — выдавать
  обновлённые yaml из `kiberkit\configs\clientN`.

## Git и состояние сессии

- Локальный репозиторий: `C:\Temp\!OpenCode-Киберпортал`, ветка `main`.
- Hub: `C:\Temp\!OpenCode-Git\hub.git`, ветка `kiberportal/main`,
  тег `kiberportal-20clients-20261031`.
- Правило работы: каждые ~300k контекста — компактизация сессии. Перед ней
  обязательно обновить `PROGRESS.md` (что сделано, числа, где остановились,
  следующий шаг) и закоммитить; после компактизации продолжать по `PROGRESS.md`,
  `git log` и `CLIENTS.md`, а не по памяти диалога.
- Секреты и клиентские конфиги в git не попадают: `.gitignore` исключает
  `SECRETS*.md`, `kiberkit/configs/`, `client-configs/`, `sandbox_portal/`,
  `portal_wg/app/`, `*.conf`, `*.exe`, `*.zip`.

## Песочница: проверка Portal WG (31.10, завершено)

Цель: проверить новый WG-слот 22 через реальное приложение **PORTAL WG 3.0.7**
(`portal_wg\PORTAL-WG-Portable_3.0.7_.zip`, внутри `PORTAL WG.exe` + `awg.exe`),
а не только серверные ключи.

Стенд:

- `tools\make_portalwg_conf.py <slot>` — собирает `.conf` из профиля кита
  (AmneziaWG: Jc/Jmin/Jmax/S1–S4/H1–H4, Address /32, DNS 1.1.1.1/8.8.8.8).
- `sandbox_portal\` — `test.wsb`, `run_test.bat`, `run_ab.bat` (артефакты,
  в git не идут). Гостевая шара: `C:\Temp\kiberportal-sandbox` → `C:\SharedHost`.
- Тест: `/installtunnelservice` → `sc query` → `awg show` → curl `api.ipify.org`
  и `generate_204` → `/uninstalltunnelservice` → shutdown песочницы.

Первый прогон (client22, 06:48):

- служба `AmneziaWGTunnel$client22` = RUNNING, интерфейс `client22` поднялся,
  адрес `10.8.2.22`, pubkey `EB+VKwZ2F+…` совпал, параметры Jc/S1–S4 применились;
- **handshake не прошёл**: `transfer: 0 B received, 788 B sent`, оба curl = timeout;
- `installmanagerservice` ругнулся на трей-иконку (не влияет на туннель);
- песочница закрылась через `shutdown`, хост показал «Подключение потеряно
  0x80072746» — это следствие shutdown, не ошибка теста.

Следующий шаг (A/B): в одной песочнице прогнать `client12` (слот, ранее
подтверждённый в песочнице 18.10) и `client22`; одновременно снять `tcpdump`
на VPS (`udp port 51821`). Это разделит три причины: UDP из песочницы,
совместимость Portal WG/AmneziaWG 3.0.5 с сервером, конкретный слот.

### Маршрутизация (важно для теста)

На хосте активен full-tunnel WARP `STR.WARP22312`; `Find-NetRoute` для
`46.226.165.226` показывает интерфейс `STR.WARP22312`. Через WARP TCP 8443
(Xray) работает, но UDP 51821, вероятно, режется. Для чистого теста нужен
временный обход только для IP VPS:

```
# elevated PowerShell
.\tools\vps_route_direct.ps1          # add 46.226.165.226/32 via 192.168.1.1
.\tools\vps_route_direct.ps1 -Remove  # restore full WARP
```

Скрипт трогает только `46.226.165.226/32`, остальной трафик остаётся в WARP.
Запуск — после подтверждения владельца (UAC).

### Итог E2E 07:18–07:20 — PASS

Тест с паузой WARP (`tools\warp_pause_test.ps1`, один UAC):

- WARP остановлен (`AmneziaWGManager` + `AmneziaWGTunnel$STR.WARP22312`),
  default route ушёл на Ethernet 4 (192.168.1.1).
- Портативный **Portal WG 3.0.7**, туннель `client22host`,
  конфиг `AllowedIPs = 10.8.2.2/32`:
  - служба RUNNING, адрес `10.8.2.22/32`, маршрут `10.8.2.2/32` через туннель;
  - **handshake 7 s**; **TCP 10.8.2.2:8443 = True**; **ping 3/3, 0% loss, ~90 ms**;
  - на сервере endpoint `109.174.48.53` (реальный IP, не WARP),
    transfer `1.79 KiB received, 3.59 KiB sent`.
- WARP восстановлен: службы Running, exit IP `104.28.244.74`; тестовый туннель
  и `/32` маршрут удалены, конфиг с ключом из temp удалён.
- Примечание: elevated-скрипт вернул `exit=1` из-за финального `Find-NetRoute`
  в `finally` сразу после старта WARP; на результат не влияет, службы и маршрут
  проверены отдельно. Логи — `sandbox_portal\results\host_result.txt`,
  `warp_pause_result.txt`.

### Результаты 07:00–07:10

- Маршрут `/32` добавлен (Ethernet 4 → 192.168.1.1) и проверен: с хоста TCP до
  VPS идёт напрямую (SSH дошёл, но auth denied — ключ ограничен/не тот source),
  **но песочница при активном маршруте потеряла DNS** (`api.ipify.org` не
  резолвится) и `tracert` вернул `1231` (network unreachable). NAT песочницы
  привязан к WARP-интерфейсу, per-IP маршрут её не выводит. Маршрут снят,
  WARP/SSH восстановлены.
- **VPS-local тест слота 22 (контейнер AmneziaWG, без участия хоста):**
  handshake `4 seconds ago`, ping `10.8.2.2` — **3/3, 0% loss**. Серверный пир,
  ключи и параметры Jc/S1–S4/H1–H4 рабочие.
- Вывод: блокер песочницы — путь через WARP, а не новые клиенты.
- Следующий тест (предложен): временный туннель Portal WG **на хосте** с
  `AllowedIPs = 10.8.2.2/32` (без default route), плюс `/32` маршрут до VPS;
  WARP остаётся включённым, один UAC, автоочистка в `finally`.

## Задачи

- [x] **Подготовлены папки обновления клиентов:** `dist\client-updates\client3…client22`
  (20 шт., 6.4 МБ, без `preshared-key`, с OpenCode-правилами). Инструкция —
  `CLIENT-UPDATE.md`; пересборка — `tools\prepare_client_updates.ps1`.
  `dist\` в gitignore (приватные ключи).
- [x] **Xray-узел в 20 kit-профилях:** WG `clientN` (3–22) ↔ Xray
  `client(N-2)` (1–20). В каждом профиле добавлен `Xray_REALITY_N` и опция в
  группе `ChatGPT-Швеция` (select; по умолчанию WG). `dist` пересобран.
- [ ] **Xray-fallback на этом ISP:** прямой TCP `8443` и альтернативные
  `2053/2083/2087/2096/9443/4443` с хоста закрыты (на VPS UFW off, порт слушает,
  self-test OK; SSH 22 работает). Через WARP Xray `client20` работал (200/204).
  Нужен рабочий транспорт (443-мультиплекс/другой хост) или использовать WG.
- [ ] **Раздать обновления** тем, у кого WG-конфиг выдан до 18.10 (с PSK):
  заменить `kiberkit\configs\clientN` папкой из `dist\client-updates\clientN`.
  **31.10: комплект пересобран и упакован** — `dist\client-updates\client3…22`
  (20 папок) + `dist\zips\clientN.zip` (20 архивов, 5.0 МБ) +
  `dist\client-updates-CHECKSUMS.txt` (sha256 yaml/prefs/zip).
  Приёмка: `python tools\verify_kit.py` = **PASS 20/20** (YAML, `mixed-port 7890`,
  `mode rule`, WG `10.8.2.N/24` без `preshared-key`, Xray `Xray_REALITY_(N-2)`,
  группа с обоими узлами, первые правила `opencode.ai`/`models.dev`,
  уникальные ключи, побайтовое совпадение с dist);
  `python tools\provision_clients.py --verify-only` = **PASS** (21 пир, 0 PSK, 20/20).
  Осталось только физически передать архивы адресатам.
- [x] **CLI поддерживает HTTPS_PROXY** (31.10): dummy-прокси поймал
  `CONNECT opencode.ai:443`; `--standalone models` через прокси вернул
  `opencode-go/*` (gpt-6-luna, claude-haiku-5-5, gemini-4-argon, grok-4.7…).
- [x] **Реальный запуск OpenCode через кит — PASS (31.10 09:02).** `P0-run.bat` →
  `switch_to_kiberportal.ps1` → `p0_verify.ps1`: WARP остановлен, маршрут до VPS
  `Ethernet 4` (напрямую), `opencode.ai`/`api.opencode.ai`/`models.dev` = **200**
  через 7890, CLI `--standalone models` = **30** моделей, `VERDICT PASS`;
  OpenCode перезапущен лаунчером с `HTTPS_PROXY` — сессия вернулась через кит.
  Подтверждение: 7 established-соединений процессов OpenCode на `127.0.0.1:7890`,
  WG-пир слота 1 на VPS — handshake 1м40с назад, трафик растёт.
  Логи: `C:\Temp\kiberportal-switch\p0.txt`, `result.txt`, `C:\Temp\opencode_models.txt`.
- [ ] **Реальный запуск OpenCode через кит (архив плана):** переключить на KiberportalX, затем
  `OpenCode-Kiberkit.bat` (ставит `HTTPS_PROXY`/`HTTP_PROXY` на 7890) или
  `tools\test_opencode_proxy.ps1`; проверить OpenCode и выбор моделей.
- [x] **OpenCode → VPS (31.10):** в 20 профилей кита, `Kiber-amnezia-06.yaml`
  и установленный профиль добавлены первые правила
  `DOMAIN-SUFFIX,opencode.ai,ChatGPT-Швеция` и
  `DOMAIN-SUFFIX,models.dev,ChatGPT-Швеция`. VPS отдаёт 200 на
  `opencode.ai`, `api.opencode.ai`, `models.dev`, `opencode.ai/zen/v1/models`.
- [x] **Kit E2E с OpenCode (31.10 07:58) — PASS.** Windows Sandbox, кит 2.0.1,
  `client22`, WARP на паузу: прокси `127.0.0.1:7890` слушает, `opencode.ai` = 200,
  `api.opencode.ai` = 200, `models.dev` = 200, exit IP `46.226.165.226`.
  WARP восстановлен (exit `104.28.244.73`). Логи — `sandbox_portal\results\`.
- [ ] Перезапустить KiberportalX (служба + GUI) для применения установленного
  профиля — UAC; делать, когда переключаемся с Portal WG на кит.

## OpenCode (31.10)

- В HODCA (`RULE-SET,HODCA,WARP`) есть `opencode.ai`, а `RULE-SET,ai` от
  codelabhq OpenCode **не содержит**. Поэтому кит отправлял OpenCode в WARP;
  TSPU ломает этот путь (`ECONNRESET`).
- VPS (Финляндия) до OpenCode достаёт: `opencode.ai` 200,
  `api.opencode.ai` 200, `models.dev` 200, `opencode.ai/zen/v1/models` 200.
- Явные правила стоят **первыми** в `rules:`, поэтому перекрывают HODCA и
  `MATCH,WARP`.
- **Kit E2E 31.10 07:58 — PASS (только HTTP через прокси):** Windows Sandbox,
  портативный кит 2.0.1, профиль `client22`, WARP на паузу. Прокси
  `127.0.0.1:7890` слушает; `opencode.ai` = **200**, `api.opencode.ai` = **200**,
  `models.dev` = **200**; exit IP `46.226.165.226` (VPS). WARP восстановлен,
  exit `104.28.244.73`.
  ⚠ **Реальный OpenCode CLI (`opencode-cli.exe`) system proxy не использует:**
  он ходит на уровне WARP, поэтому после переключения получил `ECONNRESET`.
  Но CLI **поддерживает `HTTPS_PROXY`** (проверено dummy-прокси и списком
  моделей); запускать через `OpenCode-Kiberkit.bat` (ставит 7890). TUN не нужен.
  `curl -x` 200 не доказывает работу клиента.
  В тестовом профиле было добавлено только правило `api.ipify.org → VPS` для
  проверки exit IP; в боевых профилях его нет. Логи —
  `sandbox_portal\results\kit_result.txt`, `h_*.txt`.
- Установленный профиль применится после рестарта ядра/приложения; kit-профили
  подхватываются при старте кита.

## Переключение на KiberportalX (08:22–08:35) — system-proxy не подходит для OpenCode

- 08:32 повторный запуск обновлённого скрипта: Portal WG GUI закрыт, WARP
  остановлен, KiberportalX (слот 1) поднят, `7890` слушает,
  `opencode.ai`/`api.opencode.ai` = 200, system proxy 1, маршрут через Ethernet 4.
  Лог `SWITCHED`.
- Реальный OpenCode CLI после переключения получил `ECONNRESET` (скриншот 08:35);
  пользователь закрыл кит и вернул Portal WG с рабочим конфигом.
- Причина: `opencode-cli.exe` ходит на уровне сети через WARP (established к
  `2606:4700:...:443`), а не через WinINET/system proxy. `curl -x 127.0.0.1:7890`
  = 200 был нерепрезентативен.
- Бинарь CLI содержит строки `HTTPS_PROXY`/`HTTP_PROXY` (33/28 вхождений) —
  env-proxy, возможно, поддерживается; это следующий тест, если нужен кит.
  Альтернатива — TUN-режим KiberportalX (сейчас выключен).
- **08:45 HTTPS_PROXY:** локальный dummy-прокси поймал `CONNECT opencode.ai:443`;
  CLI реально использует env-прокси. Значит, system proxy не нужен: лаунчер
  `OpenCode-Kiberkit.bat` ставит `HTTPS_PROXY`/`HTTP_PROXY`/`ALL_PROXY` на 7890,
  проверяет порт и перезапускает OpenCode. `tools\test_opencode_proxy.ps1`
  проверяет `--standalone models` через кит.
- Текущее: Portal WG/WARP активны, system proxy 0; KiberportalX GUI/core ещё
  в процессах (закрыть при необходимости).

### Switch 08:44 — сбой порядка остановки служб

- Повторный switch сорвался: `Stop-Service AmneziaWGManager` удалил службу
  `AmneziaWGTunnel$STR.WARP22312`, следующий `Stop-Service` упал с «служба не
  найдена»; rollback тоже не смог стартовать отсутствующий туннель.
  KiberportalX не запускался. Пользователь вернул Portal WG вручную.
- Исправлено: switch останавливает туннель **первым** и терпит отсутствие
  службы; rollback стартует менеджер, ждёт 2 с, стартует туннель только если
  он есть, затем запускает Portal WG.
- CLI-тест `HTTPS_PROXY` в этом прогоне не выполнялся; env-proxy решение
  остаётся в силе, нужен повторный switch уже с исправленным скриптом.

## Дзен (31.10, жалобы клиентов на «не открывается / нет картинок»)

- Матрица хостов `tools\check_dzen.py` (direct / кит 7890 / VPS): страница
  `dzen.ru` = 200 везде, реальная картинка `avatars.dzeninfra.ru` = 200,
  67 КБ, **0.33 с** direct; `yandex.ru`, `yastatic.net`, `top-fwz1.mail.ru`,
  `privacy-cs.mail.ru` = 200. Жалобу на этой сети **не воспроизвести**.
- Найдено по хостам: `rum.dzen.ru` — TLS-обрыв локально (и direct, и через кит),
  с VPS отдаёт 404 → SNI-блок провайдера (телеметрия, добавляет таймауты);
  `mdd.yandex.net` — приватный хост Яндекса с непроверяемым сертификатом
  (не наш блок); `img.dzeninfra.ru` и `dzeninfra.ru` — **нет A-записи**,
  в правила не берём.
- Применено: правила DIRECT первыми строками (после OpenCode) —
  `dzen.ru`, `zen.yandex.ru`, `dzeninfra.ru`, `yandex.net`, `yastatic.net`.
  Патчер `tools\add_dzen.py` (идемпотентный, бэкапы
  `settings-backup-3110\dzen-pre-patch\`), применён к 20 kit-профилям,
  `Kiber-amnezia-06.yaml` и установленному профилю: **22 файла**.
  `dist` пересобран (58 правил в профиле), `verify_kit.py` = PASS 20/20.
- Применение к живому ядру: `Dzen-apply.bat` → `tools\apply_dzen.ps1`
  (рестарт `KiberportalXHelperService`, проверка 7890, curl-тесты,
  перезапуск OpenCode через лаунчер). Лог `C:\Temp\kiberportal-switch\dzen.txt`:
  `dzen.ru` 200/2885, `zen.yandex.ru` 200, картинка 200/**66955**, `yandex.ru` 200.
- Разбор маршрутов: движок правил работает (ident.me через прокси = WARP
  `104.28.244.74`, напрямую = ISP `109.174.48.53`), но `dzen.ru` и раньше шёл
  DIRECT по RU-rule-set — поэтому у нас жалоба не видна.
  ⚠ Гипотеза по клиентам: у них **Portal WG без движка правил** (всё через WARP)
  либо старый конфиг кита → картинки RU-CDN через зарубежный выход рвутся.
  Решение: выдавать обновлённые `dist\zips\clientN.zip` (там правила уже есть).

## rutracker.org → VPS (15.11)

- Проверка доменов семейства: реальный только `rutracker.org`; `.com` — парковка,
  `.net/.me/.cc` — CF-заглушки/пусто, `.ws` (казино), `.site` (блог), `.top` (редирект)
  — сквоттеры, `.ru/.club/.nl/.xyz` — TLS-обрыв, `.tv/.info` — NXDOMAIN.
- С домашнего маршрута `rutracker.org` = **502** (РКН/CF), с VPS —
  **200, size=96503, time=1.04 s** (`artifacts/s1-vps-curl.log`).
- Правило `DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция` нанесено патчером
  `tools/add_rutracker.py` (идемпотентный, бэкапы `settings-backup-3110/rutracker-pre-patch/`)
  в **22 файла**: 20 kit-профилей + `Kiber-amnezia-06.yaml` + установленный профиль.
  Порядок: после правил OpenCode/Dzen, выше HODCA/RULE-SET/MATCH.
- `dist` пересобран (59 правил, 20 zip), `verify_kit.py` = **PASS 20/20**
  (`artifacts/s3-verify-kit.log`, `artifacts/s4-package.log`).
- Применение к живому ядру: `Rutracker-apply.bat` → `tools\apply_rutracker.ps1`
  (UAC, рестарт `KiberportalXHelperService`, проверки через 7890, лог
  `C:\Temp\kiberportal-switch\rutracker.txt`) — **ВЫПОЛНЕНО 15.11 14:02**:
  `port7890=True`, `rutracker.org/forum/index.php` = **200**, `dzen.ru` = **200**,
  `opencode.ai` = **200**, OpenCode перезапущен лаунчером. Контроль из сессии
  (`artifacts\s5-proxy-checks.log`): 200 / 302 / 200, `HTTPS_PROXY` = 7890.
- Харнесс: план `docs\ai\harness\plans\rutracker-vps\plan.json` (contract v3, профиль cli),
  6 шагов с `details/s1…s6.md`, `validate` = PASS; approval/gate — за человеком.

## Полная проверка списков ВПН (15.11, вечер)

- Прогон `tools/check_lists.py`: **1749** уникальных доменов из `whitelist` (467),
  `category-ru` (60), `category-geoblock-ru` (772), 32 rule-provider'ов и `NO-RU-IP` (30).
  Каждый проверялся через кит (`127.0.0.1:7890`), неуспешные — ещё и напрямую.
- Через кит ответили: RU-WHITE 219/527, GEOBLOCK-RU 170/772, HODCA 69/364, NO-RU-IP 12/30.
- 99 доменов «прокси упал → напрямую ок» перепроверены дважды: **все 99 проходят**,
  это транзиентные таймауты от 32 потоков, правил не требовали.
- 693 «мёртвых оба пути» проверены с VPS (`tools/vps_probe.sh`, 250 + 443):
  **282 ответили** (200 — 235, 403 — 24, 30x — 10, прочее 5), остальные 411 — парковки/удалены.
- Нанесено `tools/add_vps_domains.py`: **280 доменов → `ChatGPT-Швеция`**
  (после приоритетного блока OpenCode/Дзен/rutracker, выше HODCA/MATCH),
  22 профиля, бэкапы `settings-backup-3110/vps-domains-pre-patch/`.
  В профиле стало **339 правил**; `verify_kit.py` = PASS 20/20; `dist` пересобран.
- Применено к ядру 15.11 17:59: `allOk=True`, `rutracker/dzen/opencode` = 200,
  OpenCode перезапущен лаунчером (то есть через VPS, `HTTPS_PROXY` в сессии подтверждён).
- Контрольная перепроверка 282 доменов через кит: **249 ok** (217×200, 22×403 антибот,
  10 прочих 2xx/3xx). Остаток — антибот-стены и транзиентные таймауты: `amd.com`, `hpe.com`
  при точечной проверке дают 301 и через кит, и напрямую.
- Артефакты: `artifacts/list_check.csv`, `artifacts/vps_probe*.txt`, `artifacts/vps_recheck.txt`.

## Реестр ресурсов (15.11)

- `tools\lists_sync.py` — единый инструмент учёта: собирает кандидатов (списки + rule-provider'ы +
  `NO-RU-IP` + прошлый реестр), проверяет каждый домен по цепочке **кит → напрямую → VPS**,
  пишет `tools\lists\registry.csv` и перегенерирует `verified-ok.txt`, `verified-vps.txt`,
  `unavailable.txt`, `registry.md`; печатает diff к прошлому реестру; `--apply` наносит
  недостающие VPS-правила.
- Состояние реестра: **ok=768**, **vps=24**, **unavailable=406** (1750+ доменов).
- Исправлен дефект метода: список нельзя передавать через `ssh sh -s` (оболочка читает скрипт
  из stdin и `cat` съедает остаток) — только `scp` списка + `sh /tmp/vps_probe.sh`.
- Ограничение curl-проверок: антибот-стены (403) и ГОСТ-TLS (например `mos.ru`: HTTP 301 отдаёт,
  HTTPS падает с `SEC_E_INTERNAL_ERROR` и напрямую, и через кит) требуют браузерной проверки.
- `rebel666.fun/.ru` 15.11: локально 000/000, с VPS 200 → добавлены правила на VPS.
- Допроверка «TLS-обрывов» (10 доменов): `CONNECT` проходит, затем schannel рвёт рукопожатие
  (`SEC_E_ILLEGAL_MESSAGE`), `--tls-max 1.2`/`--http1.1` не помогают. В браузере через тот же
  кит открываются: `sysdig.com`, `tutanota.com` (→`tuta.com`), `mos.ru` — то есть это ложные
  negatives curl, маршруты исправны. Пропущенное правило найденного punycode-домена
  `xn----7sb7akeedqd.xn--p1ai` нанесено (парсер не принимал TLD с дефисом `xn--p1ai`),
  после рестарта портал открывается: «Портал электросетевых услуг ∙ РОССЕТИ».
- Финальный реестр: `ok-proxy` 812, `vps` 7, `unavailable` 406; профиль **363 правила**.

## Комплект для выдачи (15.11)

- `tools\make_kit_zip.ps1` собирает `dist\kiberkit\kiberkit-<дата>.zip` — программа
  `KiberportalX` + `Start.bat`/`Install-Autostart.bat`/`update.bat`/`Uninstall.bat`/
  `uninstall.ps1`/`README.md` + пустой `configs\` с инструкцией. **67.6 МБ**, профилей
  внутри нет (приватные ключи не утекают).
- `-PerClient 22` собирает `clientN-full.zip` — то же + профиль клиента, **67.8 МБ**
  (пример: `dist\kiberkit\client22-full.zip`).
- Профили отдельно: `dist\zips\clientN.zip` (~250 КБ), распаковать в `configs\`.
- Контрольные суммы: `dist\kiberkit\CHECKSUMS.txt`.
- Проверено распаковкой: 98 записей, `KiberportalX.exe` на месте, клиентских конфигов
  внутри 0, `configs\README-configs.txt` присутствует.

## Каталог раздачи переименован (16.11)

- `dist\` → **`kiberkit-client-distr\`**, внутри:
  `kiberkit-distr\kiberkit-<дата>.zip` (программа, 67.6 МБ) и
  `client-profiles\clientN.zip` (профили, по 0.24 МБ) + свои `CHECKSUMS.txt`.
- Убраны: `dist\client-updates\` (папки-дубли профилей) и `clientN-full.zip`
  (полные наборы «кит + профиль» — дублировали базовый архив).
- Скрипты: `tools\make_kit_zip.ps1` (только базовый архив),
  `tools\package_client_profiles.ps1` (профили), `prepare_client_updates.ps1` и
  `package_client_updates.ps1` удалены. `tools\verify_kit.py` теперь сверяет
  профиль внутри zip с `kiberkit\configs\clientN` — PASS 20/20.
- `.gitignore`: `dist/` → `kiberkit-client-distr/`.

## Telegram: свой MTProto-прокси (16.11)

- Причина: пул `tg-ws-proxy` (`kws*.co.uk` за Cloudflare) с домашнего ISP не
  поднимается (TLS рвётся), классический MTProto на VPS режется ТСПУ по сигнатуре
  (46 живых / **1041 `FIN_WAIT1`**).
- Решение: `mtprotoproxy` на VPS, порт **2443**, systemd `mtprotoproxy`;
  конфиг: `PREFER_IPV6 = False`, `USE_MIDDLE_PROXY = True`,
  `TLS_DOMAIN = www.microsoft.com` (fake-TLS), секрет `ee48f0…`.
- Итог: «стало в разы лучше» (подтверждено), медиа и картинки идут.
- Документация: `docs\TG-PROXY.md`; установка — `tools\setup_mtproto_proxy.sh`,
  проверка — `tools\vps\mtproto_check.sh`.
- TODO для кита (в `docs\PORTABLE-FIELD-PLAN.md`, раздел 13): переключатель
  VPS/ws, авто-переключение, персональные секреты и учёт трафика, две ссылки
  в `clientN.zip`.

## Платформа 2.1.0 (18.11) — правила отделены, полевой комплект

- `rules\base.yaml` (372 правила) — единственный источник; профили собираются
  `tools\build_profiles.py` в staging `build\profiles\`, живые конфиги не трогаются.
- `tools\promote_profiles.ps1`: бэкап → копирование → проверка (`--no-dist`) →
  пересборка раздачи → полная проверка; при провале автo-откат (проверено).
- `tools\rollback_profiles.ps1` — ручной откат.
- `opencode.json` — проектный конфиг для чужой машины.
- `tools\field\`: `make_field_kit.ps1` (комплект 146 МБ на флешку),
  `collect.ps1` (zip-диагностика), `bring_back.ps1` (коммит ветки + push/патч, `-Clean`).
- `docs\FIELD-CYCLE.md` — инструкция цикла; `docs\PORTABLE-FIELD-PLAN.md` — план.
- Теги: `kiberkit-2.0.0-r372-baseline` (до работ), `kiberkit-2.1.0-r372-portable`.
- Локальный прогон цикла: комплект собран (146.3 МБ, kit=client3), collect дал zip
  6 КБ, правка правил закоммичена, офлайн-патч 550 Б создан.

## Итог этапа 2.8.1 (18.11) и план 3.x

- Кит: **2.8.1**, 372 правила, только WireGuard (Xray удалён), сайт
  `https://kiberkit.duckdns.org` (страница с логотипом, `/latest/`, `/archive/`).
- Запуск: `Start.cmd` → `Start-All.ps1` (UAC, автопроверка обновления, диалог
  автозапуска кнопками, старт, `READY`).
- Обновление: `update-kit.ps1` (sha256, бэкап, `-Rollback`, профиль не трогает).
- Отчёты: `analyzer.ps1 -Send` → `POST /api/report` (токены, лимиты) →
  `/opt/kit-inbox` → `tools\ingest_reports.py` → `rule-proposals.md`.
- Telegram: mtprotoproxy 2443/2053/10443, fake-TLS, middle-proxy, 21 пользователь,
  `mtproto.txt` в профиле, `tg-proxy.ps1` в ките.
- Проверки: `verify_kit` PASS 20/20, `build_profiles --verify` 0 problems,
  сайт отдаёт 2.8.1, API 401 на чужой токен, Telegram 3 службы active.
- Следующий этап — **3.x: автоматизация учёта профилей**
  (`docs\AUTOMATION-PLAN.md`): реестр `data\clients.json`, `tools\clients.py`
  (`list/add/revoke/rotate/sync/stats/export`), персональные ссылки на профиль,
  админка, `issue` под ключ.
- Handoff для новой сессии переписан: `HANDOFF.md` (состояние, файлы, проверки,
  команды, грабли, хвосты).

## Этап 3.0 (18.11) — реестр клиентов и CLI

- **Сделано:** `tools\clients.py` (stdlib) + реестр `data\clients.json` (gitignore):
  `import/list/add/show/revoke/rotate/export`, меняющие — `--dry-run` по умолчанию,
  применение `--apply`.
- Миграция: 20 клиентов, приватные ключи совпали с `tools\.clients_state.json`
  (20/20), токены локально == на VPS (20/20).
- `add` (слот 23): пир на VPS через `/opt/add_wg_client_nopsk.sh`, профиль из
  шаблона client22 с заменой `ip` и `private-key`, `token.txt`, `mtproto.txt`,
  реестр + кэши + `/opt/kit-tokens.json`; откат пира при сбое локальной части.
  Факт: пиры 21 → 22, `/api/report` с новым токеном = 200, профиль открывается
  (ip 10.8.2.23/24, 372 правила, ключ уникален), `verify_kit` PASS 21/21,
  `build_profiles --verify` 21 built / 0 problems.
- `revoke` (слот 23): пир live + правка `wg0.conf` (бэкап), токен убран с VPS,
  папка → `data\revoked\client23-<stamp>`, zip из раздачи; пиры 22 → 21,
  `/api/report` со старым токеном = **401**, `verify_kit` снова PASS 20/20.
- `verify_kit.py` и `promote_profiles.ps1` переведены на динамическое число
  слотов (папки `clientN`), иначе `add` ломал приёмку.
- Секреты `artifacts\kit-tokens.json`, `artifacts\tg-secrets.json` убраны из git
  и добавлены в `.gitignore` (значения не менялись — сверено с HEAD).
- Хвост: MTProto `USERS` для нового клиента публикует `sync` (этап 3.1);
  `add` без `--skip-promote` пересобирает раздачу через `promote_profiles.ps1`.
- VERSION = 3.0.0, тег `kiberkit-3.0.0`. Сайт пока отдаёт 2.8.1 (кит не менялся),
  публикация — при следующей клиентской правке.

## Полевой тест 21.11 — беспрофильный запуск

- Тестовый ПК `DESKTOP-S89JN73`: кит 3.10.15/3.10.16, профиля нет.
- Автоотчёты: служба **Running**, приложение **Running**, ядро не запущено,
  порт **7890 False**, профиль `1791922948349.yaml` в `%APPDATA%`,
  `currentProfileId` совпадает.
- CONNECT в приложении включён, статус «Остановлено»; логи приложения —
  список публичных HTTP-прокси (сканирование), ошибок ядра нет.
- Вывод: mihomo-ядро не стартует в беспрофильном режиме; с `client4` ещё
  не проверяли.
- Следующее: обновить до 3.10.19 → проверить `client4` → если работает,
  чинить `noprofile`; если нет — разбирать автоотчёт с `core_running`
  и логами приложения.

## Этап 3.10.86 (5.12) — финальный профильный апдейтер

- `Start-All` не обновляет профиль в `-DryRun`; в обычном старте после
  обновления кита вызывает `update-kit -ProfileOnly`, если маркер версии
  профиля старый.
- Kit 3.10.86, sha `7B49A481…DC80`, сайт; архив 3.10.85/84/83; `verify` PASS.
- API `GET /api/profile` проверен: `client5.zip` 252 621 B, sha совпал,
  чужой токен — 401; `Diagnostics.cmd` в архиве отсутствует.

## Этап 3.10.85 (5.12) — фикс ProfileOnly

- `-ProfileOnly` упирался в проверку `already up to date` и выходил без
  обновления профиля, если версия кита уже совпадала. Теперь проверка
  пропускается при `-ProfileOnly`; `Start-All` догоняет профиль.
- Kit 3.10.85, sha `57C55F4E…B2B2`; архив 3.10.84/83/82; `verify` PASS.

## Этап 3.10.84 (5.12) — автообновление профиля, удаление Diagnostics

- API: `GET /api/profile` с `X-Kit-Token` отдаёт приватный
  `/opt/kit-profiles/<version>/clientN.zip`; чужой токен — 401.
- Публикация: 20 профилей загружаются в `/opt/kit-profiles/<version>`
  (chmod 700), хранятся 3 версии; в веб-корень не попадают.
- `update-kit`: после замены программы скачивает профиль по токену,
  сверяет sha256 с `latest.json`, делает бэкап и заменяет `configs\clientN`;
  пишет `profile-version.txt`. Ключи сохраняются. Режим `-ProfileOnly`.
- `Start-All`: после обновления кита догоняет профиль через
  `update-kit -ProfileOnly`, если маркер версии старый (нужно для клиентов
  со старым updater).
- `Diagnostics.cmd` удалён из кита; `update-kit` удаляет его у клиентов.
- Проверено: `client5.zip` 252 621 B, sha совпал с манифестом; `-ProfileOnly`
  на временной копии — 394 правила, private-key на месте, маркер 3.10.84;
  чужой токен — 401.
- Kit 3.10.84, sha `FFC74F41…D156`, сайт; архив 3.10.83/82/81;
  `verify_kit`/`verify_binaries` PASS.

## Этап 3.10.81 (5.12) — YouTube: владелец VPS, клиенты WARP

- Владелец: весь YouTube через VPS (`youtube.com`, `youtubei`, `googlevideo`,
  `ytimg`, `ggpht`, `youtube-nocookie`), live 408. Проверено пользователем:
  стабильно, без просадок; страница 200 за 0,88–0,91 с.
- Клиенты: base 394, `youtube.com` и `youtubei.googleapis.com` → WARP;
  `googlevideo`, `ytimg` уже WARP — весь YouTube на одном IP, без VPS.
- До этого WARP-вариант у владельца дал 15–20 мин нормы и снова просадки;
  WARP — MASQUE/UDP к `162.159.198.2` (6 портов), вероятен троттлинг UDP.
- Kit 3.10.81, sha `D95EB5D4…4089`, сайт; архив 3.10.80/79/78;
  `verify_kit`/`verify_binaries` PASS.

## Этап 3.10.80 (4.12) — hdd.by DIRECT, окно VBS, предупреждение без профиля

- `hdd.by` явного правила не имел: через кит 2,6 с (WARP), напрямую 1,19 с,
  с VPS 1,09 с. Добавлен `DOMAIN-SUFFIX,hdd.by,DIRECT`; через кит 0,84 с.
- SAMDESK (кит без профиля, 3.10.78): support 15:50 — UAC был **один раз**
  при установке службы (`service=missing`), позже Running и ключ 64.
  Повторялось окно Windows «Открыть файл» для `bin\LaunchApp.vbs` — это
  Mark-of-the-Web, не UAC.
- `Start-All`: `Unblock-KitScripts` снимает `Zone.Identifier` с
  `.vbs/.ps1/.cmd/.bat`; проверено `before=True → after=False`.
- Предупреждение WARP-only без профиля показывается один раз
  (`bin\noprofile-ack.txt`).
- `noprofile` пересобран 392: `hdd.by,DIRECT`, `play.google.com` → WARP
  (VPS в деградированном профиле нет).
- base 392; clients 392; live 403. `Nails-apply` завершён 00:58:07.
  Проверка: `hdd.by` 200/0,84 с, `play.google.com` 200/0,91 с.
- Kit 3.10.80, sha `689B5CDC…4198`, сайт; архив 3.10.79/78/77;
  `verify_kit`/`verify_binaries` PASS.

## Этап 3.10.79 (4.12) — play.google.com → VPS

- `play.google.com` напрямую: TLS reset / таймаут 15–25 с; через кит тоже,
  потому что `google.com` был `DIRECT`. С VPS — 200 за 0,17 с.
- Правило `DOMAIN-SUFFIX,play.google.com,ChatGPT-Швеция` в начало base,
  после `models.dev`; остальные Google-хосты — по-прежнему `DIRECT`.
- base 391; clients 391; live 402. `Nails-apply` завершён 23:59:28.
- Проверка: через кит 200 за 0,98 с (1,3 МБ), напрямую — таймаут.
- Kit 3.10.79, sha `1721D77A…B1ED`, сайт; архив 3.10.78/77/76;
  `verify_kit`/`verify_binaries` PASS.

## Этап 3.10.78 (3.12) — диагностика по URL из буфера

- `Check-Site.cmd`: клиент копирует адрес страницы (Ctrl+C) и запускает файл;
  URL читается из буфера (`Get-Clipboard`, fallback InputBox). Ввод домена
  вручную не нужен.
- `analyzer` v2: kit/direct код + время + байты, DNS мс/IP, ошибка curl;
  вердикты `ok/slow/needs-direct/needs-vps/dead/antibot`.
- Для `dzen.ru` автоматически: `sso.dzen.ru`, `sso.passport.yandex.ru`,
  `passport.yandex.ru`, `yastatic.net`, `avatars.mds.yandex.net`,
  `zen.yandex.ru`; остальные поддомены/зависимости — из HTML страницы.
- Отчёт `kind=resource`; `ingest_reports.py` показывает max kit/direct ms
  и таблицу `slow`.
- Проверено: `dzen.ru` — 8 хостов, kit 486 мс / direct 517 мс; sso 404,
  avatars 410 → `ok`.
- Kit 3.10.78, sha `D0A464F3…0333`, сайт; архив 3.10.77/76/75;
  `verify_kit`/`verify_binaries` PASS.

## Этап 3.10.77 (3.12) — VK Video → DIRECT

- VK video был разнесён: `vkvideo.ru`/`userapi.com`/`vk.cc` → VPS,
  `vk.com`/`vk.ru`/CDN → WARP. Страница отдавала 302 на `login.vk.ru`,
  видео/CDN не грузились.
- 12 `DOMAIN-SUFFIX` → DIRECT: `vkvideo.ru/.com`, `vk.com`, `vk.ru`,
  `vk.me`, `vk.cc`, `userapi.com`, `vk-cdn.net`, `vkuservideo.net`,
  `mycdn.me`, `okcdn.ru`, `cdnvideo.ru`.
- base 390; clients 390; live 401 (390 + 11 Telegram IP); `Nails-apply` завершён 03:32:48;
  kit 3.10.77. Проверка: `vkvideo` 302 на login за 0,27 с (было 1,0 с).
- Уточнение (3.12): прежние «425/413/412» считали все строки-списки YAML
  (прокси и группы), а не секцию `rules:`. Реальные: 401 / 389 / 388.
- sha256 `430F8C00…77AC`.

## Этап 3.10.76 (2.12) — nskgortrans → DIRECT

- `nskgortrans.ru`, `/site/rasp`, `map.nskgortrans.ru` шли через WARP
  (0,7–1,5 с); напрямую 0,05–0,14 с. В live-профиле правила не было.
- `DOMAIN-SUFFIX,nskgortrans.ru,DIRECT`: base 378; client3..22 378;
  live 389; `Nails-apply` завершён 10:42:43.
- Проверка через прокси после: 0,138/0,048/0,141 с, коды 200.
- Kit 3.10.76, sha256 `F6D85922…5DDC`.

## Этап 3.10.75 (30.11) — Telegram: владелец VPS, клиенты WARP

- base 377: 11 Telegram IP-правил убраны; `client3..22` 377; клиентский
  SOCKS5 → `MATCH,WARP` (VPS не грузится).
- Live владельца 388: 11 `IP-CIDR`/`IP-CIDR6` → `ChatGPT-Швеция` (VPS WG);
  применено `Nails-apply`; Telegram через VPS.
- Kit 3.10.75; `client4` 377; `Telegram-Proxy.cmd`; VPS меньше трафика.
- Опубликован 3.10.75, sha256 `03FD2147…7D6D`.

## Этап 3.10.74 (30.11) — Telegram через VPS: IP-правила и Telegram-Proxy.cmd

- Telegram IP (`91.108.*`, `149.154.160.0/20`, IPv6) направлены в
  `ChatGPT-Швеция` (VPS, WireGuard) с `no-resolve`; base 388, профили 388.
- Клиенту: kit 3.10.74 → Start (трей) → `Telegram-Proxy.cmd` →
  `tg://socks?server=127.0.0.1&port=7890` → Add SOCKS5. Трафик:
  Telegram → ядро → WG → VPS → Telegram.
- `Telegram-Proxy.cmd` добавлен в kit и в `make_kit_zip`; `docs\TG-PROXY.md`
  обновлён; MTProto/1443 — legacy/fallback владельца.
- Опубликован 3.10.74, sha256 `65D78954…1603` (zip с `Telegram-Proxy.cmd`).

## Этап 3.10.73 (29.11) — Telegram: SOCKS5 через ядро, 1443 fallback

- MTProto на высоких портах VPS режется DPI: VPS до Telegram достаёт
  (`core.telegram.org` 200, DC 443), но handshake с RU-сетей не проходит;
  Telegram держится за рабочий `127.0.0.1:1443` (TgWsProxy).
- Основной маршрут: SOCKS5 `127.0.0.1:7890` (mixed-port ядра) → WARP;
  проверено — работает хорошо.
- Fallback: `127.0.0.1:1443` (TgWsProxy) оставлен на машине владельца.
- `bin\tg-proxy.ps1` переписан: `add` → `tg://socks?server=127.0.0.1&port=7890`,
  `status` → SOCKS5/1443; без VPS/MTProto; баг `$vps`/`$Vps` ушёл.
- `docs\TG-PROXY.md` обновлён; `mtproto.txt`/`provision_tg_secrets.py` —
  legacy; VPS-сервисы не останавливал.
- Опубликован 3.10.73, sha256 `AF1418B1…A9E9`.

## Этап 3.10.72 (29.11) — диалог автозапуска после распаковки архива

- Kit-архив включал `bin\settings.json` (`asked=true/autostart=true`),
  поэтому после распаковки архива Start не показывал диалог и включал
  автозапуск. Теперь `New-KitArchive` временно убирает `settings.json`
  (root/bin), архивирует и возвращает; в архиве его нет.
- После распаковки архива Start.cmd снова показывает диалог со всеми
  галочками; выбор сохраняется в новом `settings.json`.
- Тест: fake kit с `bin\settings.json`; архив без него, файл восстановлен.
- Опубликован 3.10.72, sha256 `D0E57CA7…EF5C`.

## Этап 3.10.71 (29.11) — только последний kit-архив

- Cleanup оставлял все корневые `*.zip`, поэтому старые архивы копились.
  Теперь keep = **новый kit-архив** + `profiles` (если профиль сохранён);
  старые `Киберкит-*.zip`, `kit.zip` и папка `kit` удаляются.
- Kit-архив по-прежнему без старых zip/профиля (`New-KitArchive`), размер
  ~82 МБ и не растёт.
- Тест: cleanup с `new/old/other` zip и `profiles` — остаются только new +
  profiles; `kit`/bin/configs удаляются; лог `kept`/`left`.
- Опубликован 3.10.71, sha256 `036C60A6…E988`.

## Этап 3.10.70 (29.11) — kit-архив без старых архивов

- `New-KitArchive` паковал весь корень, включая старые `.zip` и `profiles`,
  поэтому архив рос: 159 → 319 МБ. Теперь исключаются все корневые `.zip`
  и папка `profiles`; архив содержит kit + `configs` (активный профиль),
  размер ~74 МБ и не растёт.
- Профиль при «Нет» — отдельный `profiles\client4.zip`.
- Тест: fake kit с `old-kit.zip`, `kit.zip`, `profiles`; новый архив не
  содержит их, профиль отдельно; cleanup сохраняет старые zip/профиль.
- Опубликован 3.10.70, sha256 `11030C8E…C55E`.

## Этап 3.10.69 (29.11) — профиль при «Нет» пакуется в client4.zip

- Раньше при сохранении профиля в `C:\kiberkit\profiles` лежал raw yaml
  (плюс старые папки). Теперь `Save-KitProfile` очищает `profiles` и
  создаёт `profiles\client4.zip` со структурой `client4\profiles\<id>.yaml`
  — как в раздаче, с номером профиля.
- `profile_q` поясняет: «Нет» → `profiles\client4.zip`; «Да» → профиль
  остаётся только внутри архива.
- Тест: `profiles` = только `client4.zip`; внутри `client4\profiles\test.yaml`;
  cleanup сохраняет папку; kit archive + profile zip.
- Опубликован 3.10.69, sha256 `18F3A17D…B1AA`.

## Этап 3.10.68 (29.11) — профиль без старых папок, лог остатков

- `Save-KitProfile` очищает `C:\kiberkit\profiles` перед копированием:
  остаётся только активный yaml, старые папки (`1791922948349`) и файлы
  удаляются.
- cleanup-скрипт пишет в `%TEMP%\kiberkit-cleanup.log` строки `kept=...`
  и `left=...` — видно, что сохранено и что не удалилось (например,
  занятая папка `kit`).
- Опубликован 3.10.68, sha256 `511A46BA…4F93`.

## Этап 3.10.67 (29.11) — этапы деинсталлятора и чистый вывод

- В консоли было три одинаковых «удалено: путь» (настройки, app data,
  store) и повторные финальные сообщения. Теперь:
  - этапы `[1/9] архив` … `[9/9] профиль и очистка`;
  - детали путей пишутся только в лог-файл (`LogOnly`);
  - в консоли итоги: «настройки и данные удалены (3 папок)»,
    «файлы Киберкит удалены (4)», «установленная копия удалена»;
  - `.bat` больше не дублирует «Удаление завершено» / ошибку / отмену.
- Зависимости проверены: архив до остановки (при сбое ничего не удаляется),
  остановка процессов → службы, установленная копия, сброс прокси, данные,
  ярлыки/автозапуск, файлы кита, профиль/очистка. Профиль копируется до
  очистки; cleanup через 20 с сохраняет все zip + profiles.
- Опубликован 3.10.67, sha256 `B30CDE40…9B98`; zip-проверки: stages/LogOnly,
  cleanup, proxy, no_dup; verify_kit PASS.

## Этап 3.10.66 (29.11) — очистка: профиль, архивы, системный прокси

- Деинсталлятор 3.10.64 удалял всё, включая профиль и архивы, даже при
  ответе «Нет» на вопрос о профиле. Причины:
  1. PowerShell case-insensitive: `$Keep` (путь профиля) и `$keep` (массив)
     — одна переменная; массив затирал путь.
  2. Путь архива с кириллицей передавался cleanup-скрипту аргументом и
     мог прийти пустым; тогда очистка удаляла всё.
- Исправлено: пути профиля/архива встраиваются в cleanup-скрипт (UTF-8 BOM),
  переменные `$KeepPath`/`$keepItems`; сохраняются **все** `*.zip` в корне
  кита, а не только новый архив; `New-KitArchive` проверяется на существование.
- Системный прокси: приложение при выходе восстанавливает прокси, а
  деинсталлятор убивает процесс — `127.0.0.1:7890` оставался, браузер без
  интернета. Добавлен `bin\proxy-reset.ps1`: сбрасывает kit-прокси в WinINET,
  WinHTTP и user env, обновляет настройки; сторонний прокси не трогает.
- Тесты: cleanup на фейковом ките — профиль + все 3 zip остаются, bin/configs
  удаляются; proxy-reset — kit-прокси очищается, 10.0.0.1:8080 сохраняется.
- Опубликован 3.10.66, sha256 `B4919332…F2A3`.

## Этап 3.10.64 (29.11) — автозапуск по выбору, junction в обновлении

- 3.10.57–3.10.62 принудительно включали автозапуск; теперь
  `Apply-Autostart` получает `settings.autostart` из диалога. Снятая
  галочка → Run-ключ удаляется, консоль «Автозапуск: выключен».
- После обновления кит один раз переспрашивает настройки (`settings.version`
  vs `VERSION`), чтобы выбор не потерялся после принудительного 3.10.62.
- В `update-kit.ps1` перед бэкапом удаляется reparse-point
  `KiberportalX\portable`; ошибка `Copy-Item ... DirectoryNotFoundException`
  при обновлении устранена.
- `Start-All` пересоздаёт висячий junction `portable` (`Get-Item` + `rmdir`
  + `mklink`), иначе он оставался битым после удаления `%APPDATA%`.
- При `autostart=off` удаляются и задачи автозапуска приложения.
- Опубликован 3.10.64, sha256 `4377FC31…04C2`; zip-проверки: honor/ask,
  junction в Start-All/update-kit, uninstaller-комплект; verify_kit PASS.

## Этап 3.10.62 (29.11) — деинсталлятор: подтверждения, архив, профиль

- Причина старого поведения: MessageBox в elevated-процессе падал;
  предупреждение молча возвращало «Да», профиль уходил в консольный
  `Read-Host`.
- Новое окно `bin\ui-ask.ps1` (cscript/VBS MsgBox, system modal, default No):
  после списка и пояснения спрашивает «Удалить Киберкит?».
- Отказ → exit 2; `.bat` печатает «Удаление отменено. Ничего не изменено.».
- Пояснение: «Стороннее ПО, сервер VPS и настройки сетевых адаптеров
  удалены и изменены не будут.»
- Перед удалением создаётся архив `Киберкит-<version>-<timestamp>.zip`
  в папке кита; если архив не создан — удаление не начинается.
- Второе окно — только про профиль: «Нет» → остаются архив и
  `profiles\<активный>.yaml`; «Да» → только архив.
- `KiberportalX\portable` junction удаляется до архива/очистки, чтобы
  не задеть `%APPDATA%`; очистка идёт через 20 с (после сообщения).
- Убрано «без лишних вопросов»; «removed 70 socket» → «Удалено сокетов: 70»;
  «кит» → «Киберкит» в видимых строках; pattern включает `kiberkit`.
- Опубликован 3.10.62, sha256 `7E0B8701…F09F`; в zip проверены новые файлы,
  архивы, профиль, junction и pattern; verify_kit PASS.

## Подтверждение 25.11 — старт без UAC

- Тестовый ПК обновлён до 3.10.59 и перезагружен: кит поднялся сам,
  UAC не было (подтверждено пользователем).
- Отчёт 23:10 (+07): `version=3.10.59`, `service=Running`,
  `helper_key_len=64`, `prefs_auto=false`, `autostart_run` корректный.
  `uac_last` остался от 14:46 — новых запросов UAC не было.
- Причина подтверждена: ключ 64 символа, но не lowercase hex; 3.10.59
  принимает любой непустой ключ.

## Этап 3.10.59 (25.11) — helper_ready без формата ключа

- Отчёт 3.10.58: `service=Running`, `uac_last=... helper_ready=False`,
  `prefs_auto=false`, `autostart_run` на месте. Автозапуск и prefs в
  порядке, значит `Test-HelperReady` отвергал ключ из реестра.
- Причина: проверка требовала ровно 64 lowercase hex. На тестовом ПК ключ
  другого формата (uppercase/GUID/строка), приложение его читает успешно.
- `Test-HelperReady` теперь принимает любой непустой `HELPER_AUTH_KEY`;
  `Ensure-HelperEnv` сохраняет существующий ключ и генерирует новый только
  если его нет. Разбор MULTI_SZ устойчив к NUL/пробелам.
- В applog добавлен `helper_key_len` (длина ключа, без значения).
- Опубликован 3.10.59, sha256 `E6CB222E…C38C`.

## Этап 3.10.58 (25.11) — старт без UAC

- По отчёту 3.10.57: автозапуск сработал (`tasks` пуст), но перед стартом
  был UAC — значит, просил `Start-All` из-за проверки helper/службы.
- Из `Test-HelperReady` убрана проверка «helper новее процесса службы»:
  работающей службы с валидным 64-hex ключом достаточно для старта без
  повышения прав. Возраст helper больше не повод для UAC на загрузке.
- `app-launch` перед запуском приложения принудительно ставит
  `autoLaunch=false`/`silentLaunch=true` в live prefs (страховка от
  `schtasks`-UAC), в applog добавлены `service`, `autostart_run`,
  `uac_last`, `prefs_auto`.
- Опубликован 3.10.58, sha256 `EC2F9800…0EFB`; в zip проверены отсутствие
  helper-проверки, патч prefs и поля диагностики.

## Этап 3.10.57 (25.11) — автозапуск после перезагрузки

- Симптом: после обновления до 3.10.56 и перезагрузки кит не стартовал.
- Причина: единственным автозапуском была задача приложения
  «КИБЕРПОРТАЛ // X»; 3.10.56 удалила её, а HKCU Run `Kiberkit`
  отсутствовал (в настройках кита автозапуск был выключен).
- `Start-All` теперь всегда ставит/чинит HKCU Run `Kiberkit` →
  `Start-All.ps1 -Quiet`; `-NoAutostart` по-прежнему отключает.
- Задачи приложения удаляются только если Run-ключ кита уже стоит —
  иначе задача остаётся резервным автозапуском.
- `update-kit.ps1` при обновлении сам создаёт Run-ключ (для будущих версий).
- Опубликован 3.10.57, sha256 `95AD81E1…BDB7`; в zip проверены
  force-autostart, Run-ключ в updater и guard.

## Этап 3.10.56 (25.11) — UAC при старте после перезагрузки

- Причина: в упакованных prefs оставался `autoLaunch=true` (упаковка
  затирала патч 3.10.53), приложение на старте пыталось создать задачу
  автозапуска через `schtasks` → UAC. Плюс `Test-HelperReady` требовал
  точного совпадения трёх env-строк и мог просить UAC из-за лишней строки.
- `build_profiles.py` теперь при сборке принудительно ставит
  `autoLaunch=false`, `silentLaunch=true`; пересобраны 21 профиль.
- `Start-All`: ждёт службу до 40 с, проверяет только валидный 64-hex ключ
  и актуальность helper; перед UAC пишет `bin\uac-last.txt`.
- При elevated-запуске: `sc config ... start= auto`, удаление задач
  «КИБЕРПОРТАЛ // X» и «... Portable» (`bin\app-tasks.txt`), чтобы
  приложение не пыталось удалять/создавать их через UAC.
- `update-kit.ps1`: то же для службы и задач + патч prefs после копирования.
- `update.bat`: VBS автозапуска теперь запускает `Start.cmd` (было
  несуществующее `Start.bat`); `uninstall.ps1` ищет `Start.cmd`.
- Отчёты `start`/`support` дополнены `admin`, `helper_ready`,
  `svc_start_mode`, `autostart_run`, `uac_last`, `prefs_auto/silent`.
- Опубликован 3.10.56, sha256 `431F4AE1…5C7C`; в zip есть
  `bin/app-tasks.txt`, prefs client4: autoLaunch=false, silentLaunch=true.

## Этап 25.11 (продолжение) — проверка маршрутов, спецификация GUI

- Проверки: `verify_kit` PASS, `verify_binaries` PASS, `latest.json` =
  3.10.54, git чист. Тестовый ПК на 3.10.53 (applog 25.11 05:37Z, ошибок нет).
- Маршрут сайта: tcpdump на wg0 VPS поймал SYN/ACK 10.8.2.1 →
  104.21.32.39:443 при запросе rutracker.org через прокси (200, 96 КБ).
  Значит сайт идёт через VPS.
- Маршрут закачек: `cloudflare.com/cdn-cgi/trace` через прокси даёт
  `ip=104.28.244.73`, `colo=HEL`, `warp=on` — WARP, не 46.226.165.226.
  `RULE-SET,torrent,WARP` + `MATCH,WARP`; правил на VPS для пиров нет.
- Спецификация панели: `docs\PROFILES-GUI-SPEC.md` (P1 read-only, P2
  unbind/revoke, P3 выдача, P4 мониторинг; API на 127.0.0.1:8090).

## Этап 3.10.54 (25.11) — торренты: сайт на VPS, закачки — WARP

- Уточнение: сайт `rutracker.org`/`rutracker.net` и `filmitorrent.net`
  остаются на **VPS** (как и было задумано). Закачки (пиры, DHT) идут по
  `MATCH,WARP` — VPS в них не участвует.
- `RULE-SET,torrent,WARP` перенесён **после** сайтовых правил, чтобы не
  перехватывать сайт; сайтовые правила восстановлены на ChatGPT-Швеция.
- Сборка/промоут: `verify` PASS; опубликован 3.10.54, sha256 `9532BEC3…6FBE`
  (372 уникальных правила).

## Этап 3.10.53 (25.11) — старт и перезапуск в трее

- У приложения есть настройка `appSetting.silentLaunch` («Тихий запуск»):
  при `true` окно на старте скрывается, остаётся значок в трее.
- Включено во всех 21 prefs кита; `Start-All` патчит и живые prefs (обе
  копии), поэтому и первый старт, и перезапуски (смена профиля, ремонт)
  идут в трей.
- Если пользователь выключит «Тихий запуск» в приложении, кит включит его
  снова при следующем старте.
- Опубликован 3.10.53, sha256 `DB87719F…D233`.

## Этап 3.10.52 (25.11) — UAC по необходимости, чистый вывод

- UAC при старте: `Start-All` больше не поднимает права всегда. Read-only
  проверка `Test-HelperReady` (служба Running, env совпадает, helper не новее
  процесса) — если всё в порядке, кит стартует без UAC; права запрашиваются
  только когда службу надо создать, починить или перезапустить.
- `$ProgressPreference='SilentlyContinue'` в `Start-All` — английская строка
  «Reading web response… (Number of bytes read)» больше не появляется.
- `upd_keep`: сообщение переформулировано — «configs\: оставляю только
  профиль этого ПК — <путь> (остальные удалены)». Смысл: апдейтер находит
  профиль машины по WG private-key и удаляет из configs чужие папки.
- Опубликован 3.10.52, sha256 `03A79800…2551`.

## Этап 3.10.51 (25.11) — WARP-фолбэк при плохом профиле

- Аренда: если профиль занят другой машиной (409) или отозван (401), кит
  больше **не останавливается**, а предупреждает и переходит в WARP-only:
  `$configs` очищается, копируется `noprofile`, приложение стартует без VPS.
- Проверка аренды перенесена **до** копирования профиля (иначе в APPDATA
  оставался чужой/отозванный профиль, и ядро шло в конфликт).
- Добавлены строки каталога p409/p410.
- TODO: графическое управление профилями (список слотов, статусы, аренда,
  unbind/revoke, выдача, мониторинг) — отдельное приложение или раздел панели.
- Опубликован 3.10.51, sha256 `773BA7C9…D042`.

## Этап 3.10.50 (24.11) — перенос, смена и запрет профилей

- Сервер: `/api/lease/release` — освобождение аренды той же машиной; кит
  вызывает при штатном выходе приложения (без ожидания 15 минут).
- Запрет: `clients.py revoke --slot N --apply` убирает токен из
  `/opt/kit-tokens.json`; `/api/lease` отвечает **401** → кит показывает
  «Профиль отозван» и **не стартует** (раньше 401 игнорировался).
- Перенос: `python tools\clients.py unbind --slot N --apply` снимает аренду
  на сервере; новый ПК занимает слот при старте.
- Смена профиля на одном ПК: Start-All сравнивает SHA256 активного профиля
  с `configs` и перезапускает кит (3.10.46); новая аренда, старая истекает.
- Проверено: claim → release → claim другой машиной = 200; dry-run unbind
  показывает хост и machine.
- Опубликован 3.10.50, sha256 `8A390DA6…9908`.

## TODO на следующий билд — отвязка профиля

- Серверная команда для владельца: `python tools\clients.py unbind --slot N`
  — удаляет аренду из `/opt/kit-leases.json`, чтобы профиль можно было
  запустить на другом ПК сразу, не ожидая 15 минут.
- `release` при штатном выходе: кит освобождает аренду, если приложение
  закрыто пользователем (не при сбое).
- Админский обход уже есть: `bin\allow-shared.txt` отключает проверку
  на конкретной машине.
- Перенос профиля: владелец делает `unbind` → отдаёт профиль → новый ПК
  занимает слот. Старый ПК при следующем старте получит 409, пока слот
  не освободят.

## Этап 3.10.49 (24.11) — machine-id привязан к железу

- `machine-id.txt` (GUID) может уехать вместе с копией папки кита; теперь
  идентификатор для аренды = SHA256(GUID | COMPUTERNAME | серийник C:),
  поэтому копия папки на другой ПК даёт другой id и получает 409.
- Опубликован 3.10.49, sha256 `BF258FE8…B879`.

## Этап 3.10.48 (24.11) — защита от второго ПК с тем же профилем

- API `/api/lease`: кит занимает профиль (`client` + `machine` + `host`);
  повторная заявка с другой машины в течение 15 минут → **409** с именем
  первого компьютера.
- `bin\lease.ps1`: заявка при старте; `machine-id.txt` (GUID) свой на каждом
  ПК; токен — из профиля (`token.txt`), иначе support-токен.
- `Start-All`: при 409 — предупреждение и **отказ запуска**; обход для
  владельца — файл `bin\allow-shared.txt`.
- `app-launch`: heartbeat каждые 5 минут, пока приложение работает.
- Проверено на API: первая машина 200, вторая 409 `{in_use:true, host:pc1}`.
- Опубликован 3.10.48, sha256 `351BFD05…68C2`.

## Этап 3.10.47 (24.11) — профиль ищется и в апдейтере, проверка без прокси

- `update-kit.ps1` (Start-Kit): перед выбором профиля вызывает
  `unpack-profile.ps1` — zip из `configs` распаковывается ещё на этапе
  обновления, а не только в `Start-All`.
- `Start-All`: проверка обновлений больше не идёт через системный прокси
  (`DefaultWebProxy = $null`) — сообщение «соединение с сервером
  не установлено» исчезает.
- Опубликован 3.10.47, sha256 `3C4B293B…5777`.

## Этап 3.10.46 (24.11) — смена профиля перезапускает кит сама

- `Start-All` сравнивает SHA256 активного профиля в `%APPDATA%` с профилем
  из `configs` (или `noprofile`). При различии принудительно перезапускает
  приложение и копирует новый профиль — даже если порт 7890 уже открыт.
- Раньше при запущенном ките `Start.cmd` выходил сразу, и новый профиль
  не подхватывался (именно это помешало client4).
- Опубликован 3.10.46, sha256 `119DCAE3…C936`.

## Решение 24.11 — ядро v1 постоянно, второй UAC закрыт

- Ядро **v1** (GOAMD64=v1) остаётся постоянным: работает на любом x86-64,
  включая Celeron G540 без AVX2. Вендорское v3 не используем.
- Второй UAC закрыт в 3.10.45: аудит 4688 показал `schtasks /Query` +
  `schtasks /Create` задачи «КИБЕРПОРТАЛ // X»; выключен
  `appSetting.autoLaunch` внутри `flutter.config` (21 prefs + живые).
- Тестовый ПК: 3.10.45, один UAC, туннель и YouTube работают, `runas`
  в applog отсутствует.

## Этап 3.10.45 (24.11) — причина второго UAC: задача «КИБЕРПОРТАЛ // X»

- Аудит 4688 (3.10.44) поймал точные команды: приложение запускает
  `schtasks /Query /TN "КИБЕРПОРТАЛ // X"`, затем `schtasks /Create …`
  с повышением (Token Elevation Full) → второй UAC.
- `flutter.autoLaunch` был выключен только на верхнем уровне prefs;
  приложение читает `appSetting.autoLaunch` **внутри** `flutter.config` —
  там оставалось `true`.
- В 21 prefs выключен `appSetting.autoLaunch`; Start-All патчит и живые
  prefs (обе копии) регуляркой по экранированному JSON.
- Фильтр задач в отчётах теперь ловит кириллицу (`\p{IsCyrillic}`).
- Пересобраны dist-профили, verify PASS; опубликован 3.10.45,
  sha256 `99920458…2AE7`.

## Этап 3.10.44 (24.11) — аудит 4688: точная команда runas

- Второй UAC появился после наших патчей (v1-ядро/helper/app.so), раньше его
  не было — нужна точная команда, которую запускает приложение.
- `Start-All`: включает аудит создания процессов (`auditpol` по GUID
  `{0CCE922B-…}` и `ProcessCreationIncludeCmdLine_Enabled=1`), ждёт 30 с
  после старта и отправляет в стартовом отчёте `proc_events` — Security 4688
  с командной строкой (фильтр cmd/schtasks + Kiber).
- Опубликован 3.10.44, sha256 `2C7222AD…5AE0`.

## Этап 3.10.43 (23.11) — applog сам собирает окружение

- applog 3.10.42 снова показал `windows runas ... resultCode:42` даже без
  автозапуска.
- `bin\diag-env.ps1`: задачи планировщика (`kiber/portal`), System-события
  7045/7036, журнал TaskScheduler Operational, времена старта службы и
  приложения.
- `App-log.cmd` и автоматический applog отправляют поля `tasks`,
  `sys_events`, `ts_events`, `svc_started`, `app_started` — виновника
  `runas` видно без чтения UAC.
- Опубликован 3.10.43, sha256 `EC33560A…4D02`.

## 23.11 — лимит отчётов поднят до 30/час

- applog 3.10.42 получил `429`: за час было 5 отчётов (start/applog на версию
  плюс support), лимит `RATE_LIMIT=5`. Поднят до 30, `/opt/report_api.py`
  обновлён, `kit-api` перезапущен.

## Этап 3.10.42 (23.11) — автозапуск приложения отключён, задачи в отчёте

- Лог 3.10.41: `windows runas ... resultCode:42` примерно через 20 с после
  старта, при этом служба **не** перезапускалась (`service_started` раньше
  `app_started`). Значит runas не про службу, а про задачу автозапуска
  приложения (`schtasks`): в prefs стоял `flutter.autoLaunch=true`.
- В 21 prefs-файле выключен `flutter.autoLaunch` — автозапуск делает кит
  своим ярлыком, приложению задача не нужна.
- `Start-All` чистит `autoLaunch` и в живых prefs (включая portable-копию).
- Стартовый отчёт получил поле `tasks` — задачи планировщика с `kiber/portal`.
- Пересобраны dist-профили (`package_client_profiles.ps1`), `verify_kit` PASS;
  опубликован 3.10.42, sha256 `4920B600…A27B2`.

## Этап 3.10.41 (23.11) — автоматический лог через 25 с после старта

- Стартовый отчёт 3.10.40 показал `[HelperAuth] Successfully synced auth key
  from registry` — ключ читается нормально; снимок лога берётся через ~6 с,
  до UAC, поэтому причина не видна.
- `app-launch.ps1`: после запуска ждёт 25 с и раз в версию отправляет
  `kind=applog` с хвостом лога (маркер `.applog-<version>` в `bin`).
- Опубликован 3.10.41, sha256 `64EC651F…CDA6`.
- Архив на сайте — **3 версии**, по решению владельца больше не храним.

## Этап 3.10.40 (23.11) — лог приложения в стартовом отчёте

- 3.10.39 подтвердил перехват: `app_log_bytes=361`, приложение пишет в stdout.
- `Send-StartReport` теперь отправляет и `app_stdout` (хвост 80 строк),
  чтобы видеть строки `[HelperAuth]` без ожидания сбоя.
- Опубликован 3.10.40, sha256 `D079F508…2E61`.

## Этап 3.10.39 (23.11) — лог приложения собирается автоматически

- `bin\app-launch.ps1` + `bin\LaunchApp.vbs`: `Start-All` запускает приложение
  через этот launcher (explorer → wscript → PowerShell без админа), который
  стартует exe с перехватом stdout/stderr в `%TEMP%\kx-app-out.log`/`.err`
  (предыдущий лог уходит в `.1`).
- `Send-SupportReport` добавляет `app_stdout` (хвост 80 строк),
  `Send-StartReport` — `app_log_bytes` (проверка, что перехват работает).
- `App-log.cmd` остаётся ручным запасным вариантом.
- Опубликован 3.10.39, sha256 `80419FB9…028A`.

## Этап 3.10.38 (23.11) — логи приложения уходят сами

- `bin\app-log.ps1` + `App-log.cmd`: останавливает приложение, запускает его
  с перехватом stdout/stderr на 25 с и отправляет хвост в `/api/report`
  (`kind=applog`, до 18 КБ). Админ не нужен; UAC в приложении можно отменить.
- Файлы добавлены в белый список сборки и в проверку обязательных файлов.
- Опубликован 3.10.38, sha256 `049456EF…65D8`.

## Этап 3.10.37 (23.11) — заглавные буквы, подтверждение portable

- Стартовый отчёт 3.10.36: `portable=True`, `service_started=12:55:09`,
  `app_started=12:55:36`, `port7890=True` — служба поднята **до** приложения,
  значит приложение больше не перерегистрирует её; второй UAC должен исчезнуть.
- Английские строки в окне обновления — от **старой** версии апдейтера: она
  печатает вывод до замены файлов, поэтому исправленные тексты и финальные
  цифры появляются со следующего обновления.
- `Say` в `Start-All` и `update-kit` делает первую букву строки заглавной.
- Опубликован 3.10.37, sha256 `7542D06C…7036`.

## Этап 3.10.36 (23.11) — русские тексты, финальные цифры, стартовый отчёт

- Причина английских строк: пары без ключа `=` в `ru.txt` игнорировались
  парсером. Добавлены ключи p400–p405: «служба готова», «распаковка»,
  «только WARP», «приложение запущено, но туннель не поднят»,
  «восстановление не удалось», «резервная копия сохранена», ошибка configs.
- Прогресс: после загрузки печатается финальная строка 100% с фактическими
  числами (раньше последняя строка показывала 73.0/74.1, потому что
  обновление шло раз в 4%).
- `Send-StartReport`: при успешном старте раз в версию уходит короткий отчёт
  (`kind=start`) с полями `portable`, `service/app_started`, `port7890` —
  чтобы поймать источник второго UAC.
- Опубликован 3.10.36, sha256 `8161C030…39FA`.

## Этап 3.10.35 (23.11) — portable-режим через junction, без службы и UAC

- Второй UAC давало приложение: при старте ядра оно вызывает `registerService`
  (проверка службы), и если ping не совпал — поднимает cmd с UAC. Патч хеша
  в `app.so` не помог.
- Решение: кит переводит приложение в **portable-режим** — рядом с exe
  создаётся junction `portable` → `%APPDATA%\KiberportalX`. Приложение
  считает себя portable, `usesHelper=false`, запускает ядро само; служба
  и `registerService` не участвуют. Данные остаются в `%APPDATA%`.
- Prefs для portable кладутся в `%APPDATA%\KiberportalX\shared_preferences.json`.
- Uninstaller сначала удаляет junction (`rmdir`), потом папку кита — иначе
  `Remove-Item -Recurse` мог зайти в цель.
- Опубликован 3.10.35, sha256 `8F2BFA35…B9D1`.

## Этап 3.10.34 (23.11) — UAC от приложения и полоска прогресса

- Причина оставшихся UAC: в `data/app.so` приложения **вшит** хеш
  вендорского ядра (`CORE_SHA256=4cd2f140…`). После замены ядра приложение
  сравнивало ping службы со старым хешем, считало helper нездоровым и каждый
  раз запускало `registerService` (UAC), затем переходило к прямому запуску.
- В `app.so` хеш заменён на `51de0f44…` (1 вхождение, длина та же).
  Теперь ping службы совпадает, `registerService` не вызывается.
- Прогресс загрузки — отдельная строка с полосой `[####----] %` голубым,
  обновляется на месте и не затирает лог; нативная полоса `Expand-Archive`
  отключена, вместо неё строка «распаковка...».
- Опубликован 3.10.34, sha256 `4D3CB653…9A84`.

## Этап 3.10.33 (23.11) — тестовый релиз для проверки одного UAC

- Функциональных изменений нет: версия выпущена, чтобы проверить новый
  порядок обновления (update-kit не запускает приложение; запуск делает
  Start-All через explorer после проверки службы).
- Ожидаемо: **один** запрос UAC — только на подъём `update.bat`.
- Опубликован 3.10.33, sha256 `489B760B…3C19`.

## Этап 3.10.32 (23.11) — апдейтер не зависит от системного прокси

- Обновление падало: `Invoke-WebRequest` за `latest.json` шёл через
  системный прокси `127.0.0.1:7890`, а кит к этому моменту уже остановлен →
  «Не удалось соединиться с удалённым сервером», откат из бэкапа.
- `update-kit.ps1`: `DefaultWebProxy = $null`, TLS 1.2, `$req.Proxy = $null`
  в загрузчике — сайт тянется напрямую.
- `Start-All` (support-отчёт) и `analyzer` (отчёт диагностики) тоже ходят
  напрямую, без мёртвого прокси.
- Для перехода с 3.10.30 нужно один раз выключить системный прокси в Windows
  перед `update.bat`; начиная с 3.10.32 это не требуется.
- Опубликован 3.10.32, sha256 `E883D137…068D`.

## Этап 3.10.31 (23.11) — один UAC вместо трёх

- Причина трёх запросов: `update.bat` поднимает себя (1); `update-kit`
  в конце сам запускал приложение и при нездоровой службе делал это через
  `-Verb RunAs` (2); затем `update.bat` вызывал `Start.cmd`, и `Start-All`
  запускал приложение ещё раз — тоже с `RunAs` (3). Плюс приложение могло
  само попросить UAC на регистрацию службы.
- `update-kit`: `Start-Kit -Launch:$false` — только профиль и служба,
  приложение не запускает; в консоль идёт «служба готова».
- `Start-All`: приложение всегда стартует через explorer (без `RunAs`);
  порядок «служба → ключ → ping → запуск» исключает UAC от приложения.
- Итог: **один** запрос UAC — на подъём `update.bat`.
- Опубликован 3.10.31, sha256 `12418A2A…F14E`.
- Заодно: причина «YouTube не идёт» на тестовом ПК — бесплатный VPN
  в браузере; после удаления кит грузит YouTube через WARP нормально.

## Состояние 23.11 — туннель на тестовом ПК работает, YouTube в Chrome нет

- 3.10.30: ядро из точной ревизии вендора `714130a…` с GOAMD64=v1
  (sha256 `51de0f44…10db`) + helper, пропатченный на этот хеш.
- Тестовый ПК: `core_running=True`, приложение показывает «Работает»,
  порт 7890 открыт. Проблема AVX2 закрыта.
- Диагностика: `www.youtube.com` через кит = **200**, напрямую = 000;
  `opencode.ai`, `dzen.ru`, `ya.ru`, `vk.com`, `telegram.org`, `github.com`
  через кит = 200. На рабочей машине через кит: страница видео YouTube = 200
  (1,5 МБ), превью `i.ytimg.com` = 200.
- Осталось: Chrome на тестовом ПК не открывает YouTube при рабочем прокси.
  Проверить: системный прокси в Chrome, расширения/VPN, инкогнито, Edge,
  текст ошибки (`ERR_*`). Если WARP у её провайдера душит видео — поставить
  client4 и перевести YouTube/`googlevideo.com` на VPS.

## Этап 3.10.30 (22.11) — ядро из точной ревизии вендора

- 3.10.29: v1-ядро из `main` **запустилось** (`core_running=True`), но
  протокол не совпал: ядро подключилось к сокету приложения и молчало,
  конфиг не приходил (в логе службы — ни строки от ядра).
- В публичном репозитории найдена **точная ревизия вендора** `714130a…`
  (buildinfo 2.0.1). Собрана с GOAMD64=v1 (в `core/go.mod` — go 1.20,
  сборка Go 1.24.6): 56 090 624 байта, sha256 `51de0f44…10db`.
  Локально проверено: с неверным сокетом штатная паника, `exit=2`.
- Helper пропатчен на новый хеш (2 вхождения, PE цел), ядро заменено.
- Опубликован 3.10.30, sha256 `A0E6E767…0C78`, 74,1 МБ.

## Этап 3.10.29 (22.11) — ядро GOAMD64=v1 и патч helper

- Причина падений: ядро 2.0.1 собрано с **GOAMD64=v3** (нужен AVX2),
  а CPU тестового ПК Celeron G540 (Sandy Bridge) не имеет даже AVX.
- На VPS собрано ядро из открытого bett_box с **GOAMD64=v1**
  (Go 1.24.6, CGO_ENABLED=0): 51 595 776 байт, sha256 `fe216735…d865`.
  Локально проверено: с неверным сокетом паникует штатно, `exit=2`.
- В `KiberportalXHelperService.exe` встроенный SHA256 ядра заменён на хеш
  нового билда (2 вхождения, длина та же, PE цел). Оригинал helper сохранён
  в `%TEMP%\opencode\helper-original.exe`; исходный бинарь есть в архиве 3.10.28.
- `Start-All`: служба перезапускается, если её exe новее запущенного
  процесса — иначе пропатченный helper не подхватится.
- Опубликован 3.10.29, sha256 `11CC0BC5…93C3`, 65,3 МБ.
- Бинарники `kiberkit\KiberportalX` в git не хранятся (gitignore); актуальная
  пара «ядро + патченный helper» лежит в опубликованном архиве.

## Этап 3.10.28 (22.11) — митигации ASLR/CFG и попытка точечного отключения

- 3.10.27: подписи `ntdll/kernel32/bcryptprimitives/advapi32` — Valid,
  IFEO/AppInit/AppCert пусты, но падают **все** запуски: с сокетом, с неверным
  аргументом, без аргументов и копия из `%TEMP%`. CPU тестового ПК —
  Celeron G540 (Sandy Bridge).
- `core-probe` читает `Get-ProcessMitigation -System` (ASLR/CFG) и bcdedit;
  если `ForceRelocateImages=ON`, точечно отключает его для
  `KiberportalXCore.exe` и повторяет запуск.
- `Start-All`: перед запуском приложения, если принудительный ASLR включён
  системно, снимает его для ядра (обратимо, только этот exe).
- Опубликован 3.10.28, sha256 `0AA684F5…0E8D`.

## Этап 3.10.27 (22.11) — проверка среды вокруг падения ядра

- 3.10.26 подтвердил: падают **оба** запуска — с сокетом и с неверным
  аргументом (0xC0000005). На рабочей машине то же ядро с неверным
  аргументом паникует штатно (`exit=2`, «dial unix … refused»), значит
  файл цел, разница в среде тестового ПК (LTSC 19044, Defender).
- `core-probe` расширен: подписи `ntdll/kernel32/bcryptprimitives/advapi32`,
  IFEO-ключ для ядра, AppInit_DLLs, AppCertDlls, запуск без аргументов и
  запуск копии из `%TEMP%`.
- Опубликован 3.10.27, sha256 `E78BC433…1F5D`.

## Этап 3.10.26 (22.11) — ядро падает с 0xC0000005

- Отчёт 3.10.25 (`core_probe`): ручной запуск ядра падает так же, как под
  службой — exit code пустой, stderr пуст; Application Error id=1000:
  **0xC0000005**, faulting module `unknown`, offset `0x1010`; повторы
  13:59, 14:02, 14:17, 14:19, 14:21. Значит дело не в службе, не в ключе
  и не в правах: ядро падает и как обычный пользователь.
- `core-probe` дополнен: версия Windows (`Win32_OperatingSystem`), список
  антивирусов (`SecurityCenter2`), контрольный запуск с несуществующим
  сокетом (отделяет окружение от сценария запуска), коды в hex.
- Опубликован 3.10.26, sha256 `9A53F699…03B1`.
- KMS на тестовом ПК не трогаем: по решению владельца это рабочая служба.

## Этап 3.10.25 (22.11) — core-probe уходит в автоотчёте

- Отчёт 3.10.24: ping службы ok, `helper_env` ok, служба получает
  `core.start`, но ядро не стартует и в stderr ничего не пишет.
- Добавлен `bin\core-probe.ps1`: находит сокет приложения в `%TEMP%`,
  запускает `KiberportalXCore.exe` вручную на 6 с, снимает exit code и
  хвосты stdout/stderr, читает Application-журнал за 2 дня и детекты Defender.
- `Send-SupportReport` при сбое добавляет поле `core_probe`; запуск только
  если ядро не запущено.
- `tools\make_kit_zip.ps1`: `core-probe.ps1` в белом списке и в проверке
  обязательных файлов архива.
- Опубликован 3.10.25, sha256 `10DFC1AD…8A42`.

## Этап 3.10.24 (22.11) — probe не попадал в архив

- Отчёты 3.10.23 с тестового ПК: `helper_env=True`, но `helper_probe` пустой.
  Причина: `tools\make_kit_zip.ps1` собирает `bin\` по белому списку, и
  `helper-probe.ps1` в нём не было. На клиенте проверка ping и авто-рестарт
  службы не запускались вовсе.
- Белый список дополнен; после сборки архив проверяется на обязательные файлы
  (`bin/Start-All.ps1`, `bin/helper-probe.ps1`, `bin/ru.txt`, `Start.cmd`,
  `Diagnostics.cmd`, `update.bat`) — иначе сборка падает.
- `Start-All.ps1`: мьютекс `Global\KiberKitStartAll` — двойной запуск
  (в логе видны два старта в 18:46:51 и 18:46:53) больше не копирует профиль
  дважды; при отсутствии probe в отчёт пишется `helper probe script missing`.
- Опубликован 3.10.24, sha256 `6DDB96AF…9205`.

## Маршруты 22.11 — HP и принтеры

- `support.hp.com`: TLS рвётся и на WARP, и напрямую с RU-IP; с VPS —
  TLS 1.3, сертификат HP в порядке. Правило `DOMAIN-SUFFIX,hp.com,ChatGPT-Швеция`
  добавлено в `rules/base.yaml` (375 правил), promote OK, живой профиль
  пропатчен.
- Fiery/EFI: `www.fiery.com` 200, `support.efi.com` 200,
  `download.fiery.com` редиректит на страницу регистрации (403 у анонимного
  curl) — это требование аккаунта, не маршрут.
- Остальные бренды (Canon, Epson, Brother, Xerox, Kyocera, Ricoh, Lexmark,
  OKI, Pantum, Konica Minolta) через кит отвечают 2xx/3xx; 403/406 — бот-стены
  Akamai для curl. Массовые правила не нужны.
- Применение правил: `Apply-routes.bat` (UAC) → `tools\apply_live.ps1`
  (стоп GUI/ядра, рестарт службы, запуск, проверка URL через 7890).

## Этап 3.10.23 (21.11) — прямой опрос службы (helper-probe)

- Написан `bin\helper-probe.ps1`: читает ключ из реестра службы, открывает
  `\\.\pipe\KiberportalX.Helper`, шлёт `helper.ping` (HMAC-SHA256 по
  `timestamp:1:method:`) и `helper.logs`, печатает SHA256 ядра и хвост лога
  службы. Режим `-Quiet`: код 0, только если ping совпал с хешем ядра.
- Проверено на рабочей машине: ping вернул `4cd2f140…ad970` = SHA256
  `KiberportalXCore.exe`, служба отдала 44 строки лога. Код выхода 0.
- `Ensure-Service`: после запуска службы — ping; при неудаче принудительный
  `Restart-Service` и повторный ping (лечит случай, когда служба поднялась
  до записи `HELPER_AUTH_KEY`).
- Автоотчёт получил поле `helper_probe` (вывод probe при сбое).
- `Diagnostics.cmd` теперь показывает probe на экране.
- `verify_kit` PASS, парсер PS OK, ASCII 0. Опубликован 3.10.23,
  sha256 `6B5FBB65…436D`.

## Этап 3.10.22 (21.11) — служба без ключа не пускала GUI (корень)

- Ядро запускает **служба**, а не GUI: на рабочей машине
  `KiberportalXCore.exe` — дочерний процесс `KiberportalXHelperService`
  (session 0). GUI лишь просит службу.
- Служба bett_box принимает запросы только при трёх переменных в
  `HKLM\SYSTEM\CurrentControlSet\Services\KiberportalXHelperService\Environment`:
  `HELPER_AUTH_KEY=<64 hex>`, `HELPER_SERVICE_NAME`, `HELPER_PIPE_NAME`.
  `sc create` из кита их не задавал → «helper requests will fail auth»,
  CONNECT молчит, `core_running=False`.
- 3.10.22: `Ensure-Service` пишет эти значения (ключ 32 байта, если нет
  валидного), перезапускает службу при изменении и только затем запускает
  приложение. GUI читает ключ из реестра (проверено по исходнику bett_box).
- `update-kit.ps1`: `Write-Progress` заменён на строки «Загрузка обновления:
  N / M МБ (P%)» каждые 20% — синий бар больше не закрывает текст.
- Автоотчёт получил `helper_env` (есть ли переменные у службы).
- Проверки: парсер PS — OK, ASCII 0, `reg add REG_MULTI_SZ` даёт 3 записи,
  на рабочей машине логика не перезаписывает ключ (idempotent), verify PASS.
  Опубликован 3.10.22, sha256 `BE455CD3…7C24`.

## Этап 3.10.21 (21.11) — перезапуск приложения без туннеля

- Автоотчёт 3.10.19: `app_running=True`, `core_running=False`, порт 7890 закрыт.
  Приложение не запускает ядро; prefs при этом не сбрасывались, потому что
  апдейтер уже поднял приложение, и Start-All шёл в ветку «уже запущено».
- `Start-All.ps1`: если приложение работает, но порт 7890 молчит дольше 20 с —
  оно закрывается (CloseMainWindow, затем Stop-Process) и запускается заново
  с уже сброшенными `is_vpn_running`/`is_tun_running`.
- Добавлена строка каталога «приложение запущено, но туннель не поднят —
  перезапускаю»; в каталог добавлено только русское значение (UTF-8).
- Проверено: парсер PS 5.1 — OK, Start-All остаётся ASCII (0 байт >127),
  `verify_kit` PASS, опубликован 3.10.21, sha256 `2A222308…EFC6`.

## Этап 3.10.20 (21.11) — «VPN уже запущен» больше не блокирует старт

- Найдено: `shared_preferences.json` кита содержал `flutter.is_vpn_running: true`
  (снят с машины владельца) и копировался клиенту при каждом запуске.
  На свежей установке приложение считало VPN поднятым и не стартовало ядро.
- Исправлено: в 21 prefs-файле сброшены `is_vpn_running`, `is_tun_running`,
  `support_dialog_*`, `masque_last_generate_at_ms`.
- `Start-All.ps1`: prefs копируются только если их нет; перед запуском
  флаги `is_vpn_running`/`is_tun_running` принудительно ставятся в `false`.
- Автоотчёт: добавлен корень `%APPDATA%\kiberportal\KiberportalX`.
- Пересобраны dist-профили (`package_client_profiles.ps1`), `verify_kit` PASS,
  опубликован 3.10.20, sha256 `1ED1C2F2…3E64`.

## Этап 3.10.19 (21.11) — тексты и предупреждение

- «VPS» без «ваш/наш», без «шведский/финский»; «сайты из списка VPS».
- Предупреждение о неполном режиме закрывается само через 15 с.
- Убрана смешанная русско-английская строка о неудачном запуске.
- В Start-All 0 русских fallback-строк; в отчёт добавлен `core_running`.
- Опубликовано 3.10.19.

## Этап 3.10.17 (21.11) — тексты обновления

- Убрано предупреждение о ручной замене папки: апдейт останавливает
  приложение сам, сообщение «Приложение было запущено — останавливаю…».
- «кит» → «Киберкит» в сообщениях, README, инструкции и документации
  (63 замены, 0 вхождений).
- Опубликовано 3.10.17.

## Этап 3.10.16 (21.11) — логи приложения в отчёте

- Отчёт о сбое дополнен: хвосты `*.log`/`*.txt` из `%APPDATA%\KiberportalX`
  и `%LOCALAPPDATA%\KiberportalX`, `currentProfileId` и id профилей.
- Повод: отчёт 3.10.15 показал `service=Running`, `app_running=True`,
  `port7890=False` — без логов ядра причина не видна.
- Опубликовано 3.10.16.

## Этап 3.10.15 (21.11) — автоотчёт, служба, UAC

- При сбое запуска кит сам отправляет отчёт на `/api/report` (support-токен,
  5/час): версия, служба, порт, профили, хвосты логов. Клиент ничего не шлёт.
- `Start-All` создаёт отсутствующую службу из `KiberportalXHelperService.exe`
  (`sc create` + start) и запускает приложение через explorer.
- `Start.cmd` без самоподъёма: UAC запрашивает `Start-All`.
- `update-kit` не откатывает файлы при неудачном старте.
- Тексты: «обновляю до», пояснение sha256, «резервная копия», «правила».
- API на VPS обновлён и проверен (`support-TEST-PC` → 200).
- Опубликовано 3.10.15.

## Этап 3.10.14 (21.11) — видимое окно и полный лог

- `Start.cmd` сам поднимает UAC и запускает PowerShell в том же окне; консоль
  остаётся до конца, при ошибке — пауза.
- `Start-All` пишет полный вывод в `bin\console.log` (`Start-Transcript`),
  плюс обычный `bin\start.log`.
- Диагностический релиз для случая «мелькнуло окно и ничего».
- Опубликовано 3.10.14.

## Этап 3.10.13 (21.11) — запуск после удаления службы

- Если службы нет или она остановлена, приложение запускается с правами
  (UAC): оно должно установить/поднять `KiberportalXHelperService`.
  Если служба работает — через explorer.
- `Start.cmd` синхронный: сообщения видны, окно не исчезает.
- Ошибки (нет exe, порт 7890 закрыт) — окном с путём к `bin\start.log`.
- Опубликовано 3.10.13.

## Этап 3.10.12 (21.11) — служба, откат, прогресс-бар

- `update-kit`: перед заменой и откатом останавливает
  `KiberportalXHelperService` и ждёт остановки — занятый exe больше не ломает
  обновление.
- Откат накладывает бэкап, не удаляя папку (нет потери при занятом файле).
- Загрузка с прогресс-баром (проценты и МБ), сообщения по-русски.
- Опубликовано 3.10.12.

## Этап 3.10.11 (21.11) — update.bat обновляет

- `update.bat`: UAC → стоп приложения → update-kit (сайт, sha256, бэкап,
  замена, сохранение configs) → чистка профилей → автозапуск → запуск, если
  апдейтер не запустил.
- `update-kit` стартует приложение через explorer, сообщения по-русски.
- Инструкция клиента: ручное обновление — `update.bat`.
- Опубликовано 3.10.11.

## Этап 3.10.10 (21.11) — окно первого запуска

- Одно окно с тремя галочками: автозапуск, ярлык на рабочем столе, ярлык в
  меню «Пуск»; кнопка «Сохранить».
- Выбор — в `bin\settings.json`; ярлыки создаются по выбранным пунктам.
- Старые настройки мигрируют: считаются отвеченными, ярлыки включены.
- Опубликовано 3.10.10.

## Этап 3.10.9 (21.11) — ярлыки и отвязанный запуск

- `Start-All` копирует профиль сам и запускает приложение через explorer:
  закрытие окна запуска не закрывает Киберкит.
- Ярлыки «Киберкит» на рабочем столе и в меню «Пуск» создаются при запуске
  и обновляются при переезде папки.
- Деинсталлятор удаляет «Киберкит», но не «USD через Киберкит».
- Опубликовано 3.10.9.

## Этап 3.10.6 (21.11) — подтверждение и лог

- Окно-предупреждение с кнопками «Да/Нет» перед удалением (по умолчанию «Нет»).
- Вопрос про профиль — тоже окно с кнопками (по умолчанию «Нет»).
- Лог в `%TEMP%`: удаляется при успехе, остаётся при ошибке; `-KeepLog`
  сохраняет всегда.
- `-Yes` пропускает диалоги и сохраняет профиль.
- Опубликовано 3.10.6.

## Этап 3.10.5 (21.11) — деинсталлятор: один вопрос

- Убраны подтверждение «удалить всё» и вопрос о бэкапе: после списка всё
  чистится безусловно.
- Один вопрос: «Удалить профиль пользователя (clientN) вместе с папкой кита?»
  Да — папка удаляется; Нет — сохраняется вместе с профилем. Нет профиля —
  папка удаляется без вопроса.
- `-Yes` сохраняет профиль по умолчанию; `-DeleteProfile` удаляет.
- В список добавлена строка профиля; `-Check` вопросов не задаёт.
- Опубликовано 3.10.5.

## Этап 3.10.4 (21.11) — «Киберкит» и выверка текстов

- Название программы везде с большой буквы: README, документация, сообщения
  запуска/диагностики, сайт, сообщение клиенту. Строчных вхождений — 0.
- Исправлены устаревшие пути: `analyzer.ps1` → `bin\analyzer.ps1`,
  `report-*.json` → `bin\reports\`, `start.log` → `bin\start.log`,
  `Start.bat --check` → `bin\Start.bat --check`.
- Ярлык «USDownloader через Киберкит»; кнопка сайта «Скачать Киберкит».
- Проверено на архиве: баннер «--- запуск Киберкита ---», «Диагностика
  Киберкита…», `Start-All -DryRun` без ошибок. Опубликовано 3.10.4.

## Этап 3.10.3 (21.11) — русский запуск

- Каталог `bin\ru.txt` + `bin\ru-lib.ps1` (PowerShell) и `bin\msg.ps1` (.bat):
  все сообщения запуска, диагностики, обновления и автозапуска по-русски.
- Переведены: Start-All, Start.bat, unpack-profile, analyzer, Diagnostics.cmd,
  update.bat, Install-Autostart.bat, Uninstall.bat; сам код остаётся ASCII,
  консоль переключается в UTF-8.
- Исправлены `Split('||')` (резал по каждому `|`) и `Trim()` (съедал пробелы
  после двоеточий).
- Проверено на архиве 3.10.3: «ПРОВЕРКА: будет использован профиль:»,
  «--- запуск Киберкита ---», «клиент: client22», диагностика по-русски.
  Опубликовано 3.10.3.

## Этап 3.10.2 (21.11) — русский деинсталлятор

- Все сообщения деинсталлятора по-русски: тексты в `bin\uninstall-ru.txt`
  (UTF-8), скрипт ASCII, консоль переключается в UTF-8.
- Добавлена чистка старых версий: ключи реестра `KiberportalX`/`kiberportal`/
  `KiberKit` (HKCU, HKLM, WOW6432Node), старые записи удаления, службы,
  ярлыки на рабочем столе (личный/общий), правила брандмауэра, остатки кита
  (`start.log`, `settings.json`, `report-*.json`, `configs\_used`,
  `bin\reports`, дубли скриптов старой раскладки). Адаптеры только показываются.
- Фильтр имён сужен до `Kiberportal|Киберпортал`: ярлык «USDownloader через
  Киберкит» больше не удаляется. `isKit` распознаёт новую раскладку.
- Проверено `-Check`: русский список, 17 сокетов, ярлыки, Run-ключ; ложных
  срабатываний нет. Опубликовано 3.10.2.

## Этап 3.10.1 (21.11) — автозапуск в bin

- `Install-Autostart.bat` убран из корня в `bin\`: автозапуск предлагает сам
  `Start.cmd` при первом запуске. В корне осталось 8 элементов + `bin`.
- Сборка кита проверена: в архиве в корне нет `Install-Autostart.bat`,
  он лежит в `bin\`.
- Опубликовано 3.10.1.

## Этап 3.10.0 (21.11) — чистый корень кита

- Корень: `KiberportalX\`, `configs\`, `noprofile\`, `Start.cmd`,
  `Diagnostics.cmd`, `Install-Autostart.bat`, `update.bat`, `Uninstall.bat`,
  `README.md`. Внутренние скрипты — `bin\`; отчёты — `bin\reports\`,
  лог — `bin\start.log`, настройки автозапуска — `bin\settings.json`.
- Скрипты вычисляют корень как родителя `bin\`; `Start.cmd` → `bin\Start-All.ps1`;
  `Start.bat` берёт `configs\` из корня; `update-kit` обновляет всё, кроме
  `configs\`, слиянием; `Start-Kit` запускает `bin\Start.bat`.
- `Install-Autostart.bat`/`update.bat`: `StartHidden.vbs` в `bin\`;
  `Uninstall.bat` → `bin\uninstall.ps1`.
- Проверено на распакованном архиве: `bin\Start.bat --check` распаковал
  client22.zip и выбрал client22; `Start-All -DryRun` — «would start with
  client22»; `update-kit -Check` читает VERSION из корня.
- Опубликовано 3.10.0, архив 3.9.0 / 3.8.2 / 3.8.1.

## Этап 3.9.0 (21.11) — диагностика после полевого теста

- `analyzer.ps1`: отчёт пишется в папку кита (было `Split-Path -Parent` → `C:\`,
  `PermissionDenied`); при ошибке — `%TEMP%`; `-Send` пропускается, если файла
  нет (раньше пустое тело → `413`).
- SSH-проверка «через VPS» отключена по умолчанию (`-WithVps` для владельца):
  именно она показывала `Are you sure you want to continue connecting` и
  перехватывала ввод — на соседнем ПК из-за неё не нажимались клавиши.
- `Diagnostics.cmd`: подсказка про закрытый 7890 и отсутствующий отчёт.
- `uninstall.ps1`: остановка процессов **до** архивации — занятый
  `*.control.sock` больше не ломает бэкап (было `Compress-Archive denied`).
- Проверки: отчёт в папке кита (3 644 Б), `vps=skip`, без SSH; отправка с
  неверным токеном — `401`, не `413`.

## Этап 3.8.2 (20.11) — fil.su → DIRECT

- `rules\base.yaml`: `DOMAIN-SUFFIX,fil.su,DIRECT` (374 правила), build+promote
  PASS; живой профиль слота 1 пропатчен (`add_live_rule.py`).
- USDownloader (`C:\Temp\USDownloader`) прокси не использует:
  `UseHTTPProxy=0`, `HTTPSviaIE=0`; его Lua-плагин `vpfileshare_v05.luac`
  падает `gt = nil` на новой JS-странице fil.su (ссылка генерируется через
  `intersheel.php` + `mydownloadlink`). Правило помогает браузерной странице и
  WinINET-запросам; для плагина нужен прямой линк или обновление.
- Замеры: страница 43 761 Б; напрямую 12.7 с, затем 202/86 Б (антибот);
  через кит 5.4 с/200. Сайт сам нестабилен — это не только маршрут.
- Спецзапуск USDownloader: `USDownloader-Kit.cmd` + `tools\usd_kit_launch.py`
  (ini → HTTP-прокси 127.0.0.1:7890, восстановление после выхода), ярлык на
  рабочем столе. Проверено: прокси ставится и снимается корректно.

## Этап 3.8.1 (20.11) — nails-mag.ru → DIRECT

- Диагноз: через WARP страница отдавала 15 806 из 108 225 Б и висела до таймаута;
  напрямую — 200 за 0.5 с. Exit-IP через прокси совпадал с прямым (WARP).
- `rules\base.yaml`: `DOMAIN-SUFFIX,nails-mag.ru,DIRECT` (373 правила),
  build + promote PASS, живой профиль слота 1 пропатчен
  `tools\add_live_rule.py` (yaml + config.yaml).
- Применение: `tools\apply_nails.ps1` / `Nails-apply.bat` (UAC). В скрипте
  закреплён запуск GUI **через explorer** и перезапуск OpenCode через
  `OpenCode-Kiberkit.bat`.
- Инцидент: запуск GUI из elevated-скрипта оставил кит без ядра (7890 закрыт,
  YouTube отвалился). Восстановлено запуском через explorer: YouTube 200/0.9 с,
  nails 200/108 225 Б/0.37 с, chatgpt 200. Урок занесён в `AGENTS.md`.
- Опубликовано 3.8.1 (373 правила), sha256 `4B8F2A54…EEE8`; архив 3.8.0,
  3.7.0, 3.4.0.

## Этап 3.8.0 (19.11) — аудит меню трея

- Меню трея принадлежит приложению (Bett Box), пункты зашиты в бинарник:
  из кита их нельзя убрать/добавить. Управляем только настройками,
  которые скрывают часть пунктов.
- Проверены 21 профиль (20 клиентов + noprofile): `trayEnhancement=false`,
  `enableTraySpeed=false`, `left=showPanel`, `right=showMenu`, `mode=rule`,
  `tun=off`, `systemProxy=on`, `autoCheckUpdate=false` — отклонений 0.
- Ключевой вывод: «Restart App» в трее не копирует `configs\clientN`
  в `%APPDATA%`; профиль меняется только `Exit` + `Start.cmd`.
  Это объясняет полевой тест: после добавления профиля 04 нажатие в трее
  не применило его (handshake слота 4 = 0).
- Добавлены `docs\TRAY-MENU.md`, разделы «Меню в трее» в README и инструкции;
  сообщение `Start.bat` дополнено.
- Логотип: `tools\build_kit_logo.py` переписан под образец (наклон, крупные
  глаза, крупные зубы в улыбке, гребень-фонтан, двухлопастный хвост, без белого
  пуза). Залито на сайт: `/logo.png` 76 140 Б, `/logo-64.png` 4 712 Б (оба 200).

## Этап 3.7.0 (19.11) — фиксы по полевому тесту

- `Start.bat`: при уже запущенном приложении печатает `[SKIP]` и инструкцию
  «трей → Выход → запустить снова», окно держится 15 с. В `--quiet` (автозапуск)
  сообщений нет; `Start-All` передаёт `--quiet` только в тихом режиме.
- Распаковка zip-профиля выполняется до guard, поэтому профиль применяется,
  даже если приложение уже запущено (вступит в силу после рестарта).
- `Diagnostics.cmd` — одна кнопка для клиента: `analyzer.ps1 -Send`; токен
  берётся из `configs\clientN\token.txt`; без профиля отчёт остаётся локально.
- `analyzer.ps1`: сообщение «send skipped: no token», если профиля нет.
- README/инструкция: запускать только `Start.cmd`, не exe.
- Полевой тест зафиксирован: `docs\FIELD-TEST-2026-11-19.md`. Слот 4 —
  handshake 0, трафик 0, endpoint пуст: профиль 04 не подключался.

## Этап 3.6.0 (18.11) — выдача под ключ

- `clients.py issue --slot N --name ... --contact ... --apply`: add
  (пир, профиль, токен, TG-секрет) + share (ссылка/код) + sync (USERS) +
  готовое сообщение в `artifacts\issue\clientN-<stamp>.txt` и в консоль.
- Сообщение: ссылка, код, срок/лимит, ссылка на кит, шаги установки
  (zip прямо в `\configs`), три TG-ссылки, проверка 2ip.io.
- `--skip-sync` — без публикации USERS (для тестов); `--dry-run` по умолчанию.
- Проверки на слоте 23: exit 0, 1 файл сообщения, 3 TG-ссылки, `Start.cmd`,
  пиры 21 → 22, после `revoke` 21, старый токен 401, `verify_kit` PASS.

## Этап 3.5.0 (18.11) — локальная админка

- `tools\admin_server.py` + `tools\admin.cmd`: `http://127.0.0.1:8098/`,
  HTTP Basic auth; логин/пароль в `data\admin.json` (0600, gitignore).
- Таблица: слот, id, имя, статус, кит, последнее соединение (WG-монитор),
  дней, МБ, выдача (срок/скачивания), действия.
- Действия: скачать zip, выдать ссылку+код (`share`), перевыпустить токен
  (`rotate --token`), отозвать (`revoke`). Все вызовы — `clients.py ... --apply`.
- Защита: loopback по умолчанию, CSRF-токен в каждой форме, `no-store`,
  `X-Frame-Options: DENY`.
- Проверки: страница 200, zip 251190 байт совпал, POST без CSRF — 403,
  действие `export` — 200 («собран»). Сервер после теста остановлен.

## Этап 3.4.0 (18.11) — профиль из zip и монитор активности

- Кит читает профиль прямо из zip: `unpack-profile.ps1` вызывается из
  `Start.bat` и `Start-All.ps1`, распаковывает единственный
  `configs\clientN.zip`, архив уходит в `configs\_used\`. Каталог `_used`
  не считается профилем (фильтр по наличию `profiles`).
  Факт: оба пути (`Start.bat --check`, `Start-All -DryRun`) распаковали
  `client22` и выбрали его.
- Серверный монитор: `tools\vps\wg_monitor.py` + `kit-wg-monitor.timer`
  (каждые 5 мин) → `/opt/kit-wg-state.json` (600): последний handshake
  (максимум за всё время), первое соединение, накопленный трафик, endpoint.
- `clients.py monitor` — таблица активности (слот, последнее соединение,
  дни, МБ) из серверного состояния; `stats` использует монитор, live dump —
  только если монитор старше 15 мин. Факт: 21 пир, client3 — 422.5 МБ,
  источник «монитор VPS».
- VERSION 3.4.0; кит пересобран и опубликован.

## Этап 3.3.0 (18.11) — выдача профилей через сайт

- `clients.py share/unshare`, `share --list`: персональная ссылка
  `/p/<token>/clientN.zip` (TTL, лимит скачиваний) + одноразовый код
  (8 символов, 24 часа). Файл лежит вне корня сайта:
  `/var/www/kit-private/<token>/`, публикуется `/opt/kit-delivery.json` (600).
- Caddy 2.6.2: `handle_path /p/*` → `forward_auth` в kit-api → `file_server`
  из приватного каталога; `/get` — страница ввода кода.
- kit-api: `/api/auth` (срок, лимит, счётчик), `/api/claim` (5 попыток/час на IP,
  200/час, задержка 0.3 с, одноразовый код). Состояние —
  `/opt/kit-delivery-state.json` (600).
- `revoke` гасит выдачу; `stats` подтягивает скачивания и «код использован».
- Ручная передача zip сохранена: `export --slot N` и обычный `clientN.zip`
  работают без ссылки и кода (проверено после unshare).
- Проверки: GET ссылки 200 + sha256 совпал; 3-е скачивание 410; claim 200;
  повтор 404; 4 неверных кода → 404/404/404/429; `unshare` → 404; `/get` 200.
- VERSION = 3.3.0, тег `kiberkit-3.3.0`. Сайт отдаёт кит 3.2.0 (не менялся).

## Этап 3.2.0 (18.11) — кит без профиля

- `tools\build_noprofile.py` → `kiberkit\noprofile\`: деградированный профиль
  без WireGuard-узла VPS, группа `ChatGPT-Швеция` удалена, её правила → `WARP`,
  DNS без привязки к VPS. Проверка: YAML валиден, 6 WARP-прокси, 372 правила,
  ссылок на VPS и ключа клиента нет.
- `Start.bat`/`Start-All.ps1`: 0 папок в `configs\` — не ошибка, а режим
  «только WARP»: окно-предупреждение (`noprofile-warning.txt`), `READY
  (NO PROFILE)`, запись в `start.log`, в приложении профиль называется
  «КИТ БЕЗ ПРОФИЛЯ (только WARP)». 2+ папки — ошибка как раньше.
- README кита переписан под два режима (с профилем / без), убрано описание
  «20 профилей» из сайтового архива.
- `-DryRun` больше не запускает кит и не проверяет обновления; апдейтер
  сравнивает версии (не откатывается на старую).
- Приёмка: архив 67.8 МБ, 167 файлов, `noprofile\profiles\providers` 50 файлов;
  распакованный архив: `Start.bat --check` → `noprofile`, `Start-All -DryRun` →
  `would start with noprofile (WARP only)`.
- Опубликовано: `https://kiberkit.duckdns.org` отдаёт **3.2.0**, sha256
  `D8FFDC68…9615` совпал; архив старых версий 2.8.1, 2.8.0, 2.7.3.

## Этап 3.1 (18.11) — sync и учёт

- `clients.py sync`: сверка VPS с реестром — недостающие пиры в `wg0.conf`
  (+бэкап) и live, токены только при расхождении, `USERS` MTProto с сохранением
  записи владельца, перезапуск только изменённых служб; лишние пиры — `--prune`.
  Факт: снятый live-пир client4 возвращён, фейковый пир слота 250 удалён
  (`--prune`), пиров 21; токены и MTProto — «синхронно».
- `clients.py stats`: `awg dump` (handshake/rx/tx) + отчёты `/opt/kit-inbox`
  → `last_seen`, накопленный `traffic_mb` (переживает сброс счётчика),
  `kit_version` из отчёта, `спящий` при простое > 30 дней; по умолчанию пишет
  реестр (`--dry-run` — предпросмотр), обновляет `CLIENTS.md`.
- `list --by-seen`: давно не выходившие первыми.
- VERSION = 3.1.0, тег `kiberkit-3.1.0`. Кит не менялся, сайт отдаёт 2.8.1.

## Следующий шаг

- **OpenCode:** system proxy не работает; CLI поддерживает `HTTPS_PROXY`.
  Лаунчер `OpenCode-Kiberkit.bat` готов; следующий шаг — переключить на
  KiberportalX, прогнать `tools\test_opencode_proxy.ps1`, затем лаунчер и
  проверить OpenCode/модели. TUN не нужен.
- Раздать `dist\client-updates\clientN` клиентам со старыми PSK-конфигами.
- Xray-fallback: на этом ISP прямой TCP 8443/альтернативные порты закрыт;
  на других сетях проверить, при необходимости — 443-мультиплекс или другой хост.
- E2E WG (Portal WG) закрыт: 20 WG-конфигов (слоты 3–22) и 20 Xray (1–20)
  готовы к раздаче; в kit-профилях оба узла.
- При выдаче оставлять в `configs\` только папку этого клиента.
- Для будущих WG-тестов при активном WARP использовать
  `tools\warp_pause_test.ps1` (пауза WARP + host-тест + восстановление).
