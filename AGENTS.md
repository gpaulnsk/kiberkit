# AGENTS.md

Проект: настройка обхода блокировок (ChatGPT/Gemini) через собственный VPS
пользователя для приложения **КИБЕРПОРТАЛ // X** (ядро Mihomo/Clash.Meta).

## Как продолжить работу

> **Статус 18.11.2026:** Киберкит **2.6.0** — правила в `rules\base.yaml`,
> сборка через `tools\build_profiles.py` (staging), применение через
> `tools\promote_profiles.ps1` (бэкап + автo-откат).
> Сайт раздачи: **`https://kiberkit.duckdns.org`** (`latest.json`, `releases/`),
> публикация — `tools\publish_release.ps1`; обновление у клиента —
> `update-kit.ps1` (sha256, бэкап, откат, профиль не трогает).
> Анализатор `kiberkit\analyzer.ps1` отправляет отчёт на `/api/report`
> (персональные токены), дома разбор — `tools\ingest_reports.py`.
> Telegram: свой MTProto-прокси, у каждого клиента свой секрет, в профиле
> `mtproto.txt` (3 порта, fake-TLS), в ките `tg-proxy.ps1`.
> **Xray убран полностью** (в профилях только WireGuard, контейнеры остановлены).
> Полевой комплект — `tools\field\*`, инструкции `docs\CLIENT-GUIDE-RU.md`,
> `docs\FIELD-CYCLE.md`.
> Теги: `2.0.0-r372-baseline`, `2.1.0-r372-portable`, `2.2.0-r372-analyzer`,
> `2.2.1-r372-no-xray`, `2.3.0-r372-site`, `2.4.0-r372-updater`,
> `2.5.0`, `2.6.0`.
>
> **Статус 31.10.2026 (архив):** 20 клиентов готовы — WireGuard-слоты 3–22
> (`kiberkit\configs\client3..client22`) и Xray 1–20 (`client-configs\client1..20`).
> Сервер: 20 пиров live без PSK, `xray-reality` перезапущен с 20 UUID.
> Проверки: `python tools\provision_clients.py --verify-only` = PASS
> (20/20 ключей, 0 PSK), `python tools\test_xray_client.py` = exit IP
> `46.226.165.226`, generate_204 = 204; WG E2E через Portal WG 3.0.7
> (client22, WARP на паузу) = handshake 7 с, TCP 8443 OK, ping 3/3.
> OpenCode (`opencode.ai`, `models.dev`) направлен на VPS первыми правилами
> в 20 kit-профилях и установленном профиле; VPS отдаёт 200.
> Kit E2E 31.10: `opencode.ai`/`api.opencode.ai`/`models.dev` = 200 через
> прокси кита, exit IP `46.226.165.226`; WARP восстановлен.
> ⚠ Реальный OpenCode CLI не использует system proxy (ходит через WARP);
> switch на KiberportalX дал `ECONNRESET`, возвращён Portal WG. CLI
> **поддерживает `HTTPS_PROXY`** (проверено); запускать через
> `OpenCode-Kiberkit.bat` (7890), TUN не нужен.
> В 20 kit-профилей добавлен Xray-fallback; на текущем ISP прямой TCP 8443
> и альтернативные порты закрыты — fallback только через WARP/другую сеть.
> Детали — `PROGRESS.md`, `CLIENTS.md`.

1. Прочитай `SESSION_STATE.md` — там полный контекст, статус, следующий шаг
   (ключи — в `SECRETS.local.md` рядом, файл ПОД gitignore, в git не попадает).
   Это главный handoff-файл, обновляй его по ходу.
2. **Где остановились (14.10):** ВСЁ РАБОТАЕТ на **установленной 2.0.1** — DNS-фикс (DoH через туннель)
   применён и проверен (gemini=200, chatgpt=403=CF challenge), WARP-слой включён, Xray VLESS+REALITY (8443)
   развёрнут и протестирован, мультиклиентность WG+Xray готова (10 слотов), портативный кит `kiberkit/`
   собран и пройден тестом. Детали — `SESSION_STATE.md`.
   **14.10 вечер: починен режим «Правила»** — в профилях были обрезаны URL rule-provider (18 шт.),
   восстановлены из эталонного профиля `1788411573381`, правила докачаны (`tools/fetch_missing_rulesets.ps1`),
   ядро перезапущено. ChatGPT/Gemini открываются в браузере, RU — DIRECT, WARP — WARP, AI — VPS.
   ⚠ curl на chatgpt/claude даёт 403 даже с VPS — это антибот Cloudflare, не проблема туннеля.
   **Также добавлена страховка `category-geoblock-ru` → DIRECT** (773 домена, требующие РФ-IP):
   WARP сейчас егress-ит из РФ (Cloudflare-узел ближайший к Новосибирску), но при автопереключении
   на другой WARP-узел egress может стать заграничным — эти сайты тогда отвалились бы. Правило стоит
   ПЕРЕД WARP-правилами. ⚠ ГРАБЛИ (уточнено 16.10): ядро НЕ перечитывает профиль при рестарте сервиса,
   НО правка runtime `config.yaml` тоже бесполезна — это view-файл, ядро читает свой конфиг из
   systemprofile. Единственный источник — ПРОФИЛЬ + elevated-рестарт службы: см. «ФИКС 16.10» в SESSION_STATE.
   Ответ на вопрос о смене WARP-ноды: правила доменные, они не собьются; меняется только exit-IP
   группы WARP, AI (VPS) и геоблок-RU (DIRECT) от этого не зависят.
   Тест-листы: `tools/mass_check.ps1` (RU-white/geoblock/HODCA/NO-RU-IP/curated), `tools/noruip_check.ps1`,
   `tools/recheck.ps1`; выборки списков в `tools/lists/`.
   **15.10: `tavily.com` → VPS (ChatGPT-Швеция)** — правило `DOMAIN-SUFFIX,tavily.com,ChatGPT-Швеция`
   добавлено в 13 файлов (runtime + профиль + копии + 9 китов), скрипт `tools/add_tavily.py`,
   бэкапы `settings-backup-1410\tavily-pre-patch\`; ядро перезапущено, через прокси tavily=HTTP 200.
   Детали — `SESSION_STATE.md` (раздел «ФИКС 15.10»).
   **15.10 ночь: `turbobit.net` → VPS** — turbobit в реестре РКН (DIRECT мёртв: TCP проходит, TLS рвётся
   по SNI), а через WARP бесплатное скачивание падает из-за привязки сессии к плавающему exit-IP
   («Доступ с этого IP для данной ссылки невозможен»). Правило `DOMAIN-SUFFIX,turbobit.net,ChatGPT-Швеция`
   нанесено после tavily-строки в те же 13 файлов (`tools/add_turbobit.py`), ядро перезапущено,
   сквозной flow через прокси → downloadUrl. ⚠ ГРАБЛИ: PS 5.1 режет кавычки в `-d` (тело JSON отдавать
   `@"файл"`); API = `https://app.turbobit.net/api`. Подробности — `SESSION_STATE.md` («ФИКС 15.10 НОЧЬ»).
   **Локдаун интерфейса (14.10 ~20:00): `tools/lockdown_ui.ps1`** — дашборд 14→6 виджетов, один профиль
   (старые 4 в `profiles-disabled/`), mode=rule, авто-обновления выключены (пин 2.0.1), кит: окно 800×700
   + скопирован кэш правил (32 файла). Бэкап всех трёх JSON — `settings-backup-1410/`; вернуть = скопировать
   их обратно и перезапустить GUI. Настройки после рестарта проверены — не откатились.
   Найден настоящий portable **2.0.4** — протестирован и **ОТВЕРГНУТ** (решение пользователя): less
   отработана — при свежем старте сбрасывает узел на DIRECT (утечка IP) и сломан WARP-тумблер (MASQUE,
   битый health-check). Остаёмся на 2.0.1. WARP health-check URL пофикшен в профиле (gstatic generate_204).
   ⚠ Клоны «Киберпортал X» (zip 186 МБ / msi 188 МБ, Kotlin, `com.kibershchit.x`) — НЕ запускать:
   это другой продукт без VPN-ядра. Настоящий установщик — `KiberportalX-...-setup.exe`
   (подпись Kibershield, версия 2.0.1+2026081265).
   **16.10: «нейросети не работают» — ФИКС ПРИМЕНЁН И ПРОВЕРЕН E2E.** Корень архитектуры:
   `%APPDATA%\KiberportalX\config.yaml` — ТОЛЬКО view (GUI перезаписывает при старте, ядро не читает);
   реальный конфиг ядра — в `C:\Windows\System32\config\systemprofile\AppData\Roaming\KiberportalX\`
   (ядро = дочерний процесс службы, session 0/SYSTEM, доступа от paul нет). Правки маршрутов = ТОЛЬКО
   профиль (патчер `%TEMP%\opencode\patch_profile_ai.py`: 9 AI-доменных правил САМОМ ВЕРХУ в 12 файлов,
   группа ChatGPT-Швеция без DIRECT) → elevated `Restart-Service KiberportalXHelperService` (UAC) →
   старт GUI (без GUI ядро НЕ поднимется). Контроль: deepl/chatgpt/claude → 46.226.165.226 (FI),
   gemini=200, vk=200 DIRECT, cloudflare=WARP. Также: починен баг `fix_provider_paths.ps1`
   (Write-Output в MatchEvaluator вклеивал `path fixed:`-строки в view-конфиг), `mode: global` в view —
   фантом (фактически rule), охота на mrs-перехватчик закрыта (метки доменов = бинарный trie).
   **КИТ v2 (16.10):** `Start.bat` — лог `start.log`, автозакрытие окна через 30 с (вместо вечного
   pause), guard «приложение уже запущено → ничего не делает» (лечит висящие окна автостарта и дубли
   значков на ПК клиента); `Install-Autostart.bat` — скрытый запуск через `StartHidden.vbs`;
   README обновлён. ⚠ ГРАБЛЬ СЕССИИ: .bat, записанный write-тулом, получает LF-окончания, а cmd.exe
   в LF-батчах КОРМАЖИТ многострочные `( … )`-блоки (фантомные ветки, битые редиректы) — после любой
   записи .bat конвертировать в CRLF. Фантомные (повторяющиеся) значки трее = призраки force-kill'ов
   при ОДНОМ живом процессе — убираются наведением/рестартом explorer; штатно выходить через меню трея.
   **TODO (по запросу): китайские сайты/маркетплейсы (aliexpress)** — матрица маршрутов DIRECT/WARP/VPS,
   пробный прогон уже сделан (все домены доступны с обоих маршрутов, см. «TODO 16.10» в SESSION_STATE).
   **17.10: «aliexpress не работает» — ФИКС ПРОВЕРЕН БРАУЗЕРОМ.** `aliexpress.ru→DIRECT` (корзина
   грузится с прокси ✓), `alicdn.com→DIRECT`, `aliexpress.com→ChatGPT-Швеция` (браузер редиректит
   .com на .ru из-за куек — это не маршрут; инкогнито = международная страница). Патчер
   `tools/add_aliexpress.py` (12 файлов, бэкапы `settings-backup-1610\`), применение — UAC-рестарт
   по процедуре. ⚠ ОПРОВЕРЖЕНИЕ 16.10: путь `systemprofile\...\KiberportalX` НЕ существует — конфиг
   ядра пушится GUI в живое ядро по unix-сокету (`%TEMP%\KiberportalX_<pid>.sock`), API нет;
   view-конфиг при старте GUI НЕ перезаписывается. ⚠ curl-тесты AliExpress НЕВОЗМОЖНЫ (x5sec
   JS-челлендж всем IP, даже VPS) — только браузер. Рабочий режим (директива пользователя):
   жалоба на ресурс → диагностика → правило в нужный список → UAC-рестарт → браузерная проверка.
   **17.10 вечер: mysku (2 волны) + аудит РУ-сайтов.** `mysku.club/mysku.ru→DIRECT` (текст) и
   `mysku-st.net/mysku-st.ru→DIRECT` (иллюстрации CDN, 77 URL в посте, WARP душил) — браузер
   подтвердил «всё прогрузилось»; патчер `tools/add_mysku.py`. Разовый аудит
   `tools/audit_ru_sites.py` (35 сайтов/173 хоста, отчёт `tools/audit/ru_sites_audit_1710.txt`):
   массового класса «WARP душит РУ-ресурсы» НЕТ (44 не-.ru хоста здоровы), подтверждены
   `*.1tv.ru` и `corp.ivi.ru` → нанесены `tools/add_ru_audit.py` (12 файлов, бэкапы
   `settings-backup-1710\`). **ВЕРДИКТ: точечный режим основной, GEOIP,RU,DIRECT НЕ наносим**
   (2 семейства из 173 не оправдывают: РКН-заблокированные с DIRECT мертвы — класс turbobit).
   ⚠ бот-стены (wb/ozon/avito/citilink/dns/mvideo) curl не проверяет — только браузер.
   **18.10: деинсталлятор кита (Uninstall.bat/uninstall.ps1 — протестирован в песочницах 12/12+8/8,
   см. раздел «ДЕИНСТАЛЛЯТОР»; днём закрыты 3 дыры: `%APPDATA%\kiberportal`-store, общая Startup-папка,
   задачи планировщика) + автозапуск приложения починен вручную** — тумблер в GUI 2.0.1 битый
   (пишет флаг, ничего не регистрирует; тест пользователя подтвердил), создан HKCU Run `KiberportalX`,
   проверка — при следующей перезагрузке (см. «АВТОЗАПУСК ПРИЛОЖЕНИЯ» в SESSION_STATE).
   **Sandbox-стенд собран и РАБОТАЕТ** (`sandbox_share\` + `sandbox_test.wsb`, шара → `C:\SharedHost`;
   SVM в UEFI включён пользователем 18.10 — диагностика фаз 7–10 прошла; результаты фаз —
   `sandbox_share\results\`). ГРАБЛЬ UAC:
   у .ps1 на машине НЕТ runas-verb — поднимать через `powershell.exe ... -File script.ps1 -Verb RunAs`;
   у .bat runas есть (путь Uninstall.bat валиден).
   **18.10 ВЕЧЕР: КОРНЕВОЙ БАГ НАЙДЕН — PSK ЛОМАЕТ HANDSHAKE (вывод из песочницы).** Ядро 2.0.1
   шифрует WG-инициативу с preshared-key нормально (сервер отвечает), но молча отбрасывает
   PSK-зашифрованный response — handshake не завершается НИКОГДА. Работал только слот 1 (без PSK).
   Доказательство: слот 12 без PSK → handshake за секунды, трафик пошёл (фаза 10).
   **Фикс применён**: сервер — все пиры пересозданы БЕЗ PSK (`tools/strip_psk.sh` +
   `strip_psk_live.sh`, ключи сохранены, все 11 `psk=(none)`), кит — `preshared-key` удалён из
   client3..client11, `add_wg_client.sh` = без PSK по умолчанию (переключатель `USE_PSK=1`
   на будущее), `make_client_kit.ps1` переписан. ⚠ Клиентам со старыми конфигами раздать
   обновлённые yaml (одна строка отличия). Баг-репорт готов: `BUGREPORT-psk-2.0.1.md`
   (отправка — gitverse tasktracker `cyberportal/CYBERPORTAL_X` / t.me/strbypass).
   ⚠ Серверные .sh — ТОЛЬКО POSIX sh (dash на VPS: bash-синтаксис ${var:0:N} роняет циклы).
   Из песочницы ещё выяснено: приложение хранит профиль verbatim (экспорт = файл байт-в-байт),
   но в ядро пушит пересобранный конфиг (external-controller/log-file вырезаются), связь с ядром
   = свой протокол по unix-сокету; UI-логи handshake-отбрасывание не показывают (санитайзер).
   Детали всех пунктов — `SESSION_STATE.md` (разделы «ФИКС 16.10», «ФИКС 17.10», «TODO 16.10»,
   «ДЕИНСТАЛЛЯТОР КИТА», «WINDOWS SANDBOX», «ДИАГНОСТИКА 18.10 … PSK»).
3. Актуальные артефакты в этой папке:
   - `Kiber-amnezia-06.yaml` — клиентский конфиг (копия; оригинал в `C:\Temp\Amnezia\Kiber-amnezia-05.yaml`)
   - `wg0.conf`, `start.sh` — серверные файлы (копии того, что на VPS в `/opt/amnezia/`; FORWARD-правила уже в start.sh)
   - `setup_xray.sh`, `fix_reality_keys.sh`, `add_wg_client.sh`, `rm_wg_client.sh` — серверные скрипты
     (залиты на VPS в `/opt/`; add_wg_client.sh с 15.10 отвергает номер 2 — 10.8.2.2 = сервер);
     `client-configs/` — 20 готовых Xray-клиентов; `CLIENTS.md` — раздача доступа
   - `kiberkit/` — переносной комплект Windows под 2.0.1: ОДНА папка программы + `configs\client3..client22`
      (20 готовых конфигов = WG-слоты 10.8.2.3–22; слот 1 — машина владельца; слот 2 ЗАПРЕЩЁН — это адрес
      сервера wg0; перед раздачей оставить в configs\ только конфиг этого клиента) + `Start.bat`
      (автовыбор: единственная папка в configs\, иначе ERROR; режим --check; ветка `this-config\`
      УПРАЗДНЕНА 18.10 по решению владельца) + Install-Autostart.bat + update.bat (обновление у клиента:
      остатки программы → в configs\ остаётся только конфиг
      этой машины по WG private-key → освежение автозагрузки → запуск Start.bat; сухой тест KIBERKIT_TEST=1)
     + Uninstall.bat/uninstall.ps1 (полное удаление программы со следами: служба, Program Files через
     штатный unins000/VERYSILENT, %APPDATA%/%LOCALAPPDATA% с бэкапом-zip на рабочий стол, сокеты, ярлыки
     меню, автозапуск; опционально удаляется и папка кита; режим --check без UAC; тесты в песочницах 18.10,
     реальную установку тестами НЕ удалять) + README.md; туннель стартует сам (autoRun=true)
   - `tools/` — вспомогательные скрипты: `dnsq.ps1` (raw DNS), `stab_test.ps1`/`dns_stab.ps1`/`load_test.ps1`
     (стабильность/нагрузка WG), `xray_stab.ps1` (стабильность Xray), `get_xray.ps1` (загрузка xray.exe),
     `fix_ruleset_urls.ps1`/`fix_runtime_config.ps1`/`fix_provider_paths.ps1`/`fetch_missing_rulesets.ps1`
     (восстановление URL и файлов правил — фикс режима «Правила» 14.10), `check_sites.ps1` (батарея сайтов),
     `add_geoblock.ps1`/`patch_runtime_geoblock.ps1` (добавление category-geoblock-ru→DIRECT в профили и
     runtime-конфиг), `mass_check.ps1`/`noruip_check.ps1`/`recheck.ps1` (масс-тесты доступности + exit-IP-пробы),
     `lockdown_ui.ps1` (локдаун UI: свёртка дашборда, один профиль, mode=rule, пин версии, правки кита),
     `make_client_kit.ps1` (генератор клиентских конфигов: слот на VPS + папка kiberkit\configs\clientN),
     `add_tavily.py`/`add_turbobit.py` (вставка доменных правил в 13 файлов, идемпотентные),
     `tb_flow.sh` (тест API turbobit с VPS), `tb_warp_test.ps1` (то же через прокси),
      `add_wg_client_nopsk.sh`/`strip_psk.sh`/`strip_psk_live.sh`/`show_wg_dump.sh`
      (18.10: PSK-баг — слот без PSK + массовое снятие PSK с пиров + live-состояние wg0; POSIX sh!),
     `tools/lists/` — выборки списков (whitelist/category-ru/category-geoblock-ru)
   - `xray-test/` — локальный тестовый Xray-клиент; `appdata-backup-1410/` — бэкап настроек %APPDATA% до
     portable-эксперимента (удалить, когда 2.0.1 подтвердит стабильность)
   - Установщик `KiberportalX-2.0.1-windows-amd64-setup.exe` (для раздачи) и архив portable 2.0.4
     (отвергнут, оставлен как запасной источник — 70 МБ). Клоны-Киберщит и прочий мусор удалены 14.10.

## Ключевые команды
- SSH на VPS (без пароля): `ssh root@46.226.165.226`
- Состояние сервера WG: `ssh root@46.226.165.226 "docker exec amnezia-wg awg show wg0"`
- Лог сервера: `ssh root@46.226.165.226 "docker exec amnezia-wg cat /opt/amnezia/start.log"`
- Пересоздать контейнер (после правки start.sh/wg0.conf): команда в `SESSION_STATE.md` → «FORWARD-фикс»

## Правила / грабли
- НЕ трогай оригинальный стек Amnezia (`amnezia-awg2`, `amnezia-xray`, `amnezia-dns`) — он не для Clash.
- Windows PowerShell ломает экранирование в ssh/docker. Всегда: написать `.sh` → `scp` → выполнить.
- Правила/ключи хранятся на VPS в `/opt/amnezia/`; локальные копии в этой папке — для справки,
  при изменениях синхронизируй обе стороны.

## Правка маршрутов и перезапуск кита (20.11.2026)

Машина владельца работает с **установленным** KiberportalX из
`C:\Program Files\KiberportalX`, её профиль — слот 1 (`10.8.2.1`) в
`%APPDATA%\KiberportalX\profiles\*.yaml`. Папка `kiberkit\configs`
(слоты 3–22) к этой машине не применяется.

Порядок правки маршрута:

1. Правило — только в `rules\base.yaml` (в начало, после AI-правил).
2. `python tools\build_profiles.py --write` → `tools\promote_profiles.ps1`
   (должно быть `PROMOTE OK`).
3. Живой профиль: `python tools\add_live_rule.py DOMAIN-SUFFIX,<домен>,DIRECT`
   (патчит yaml и `config.yaml` в `%APPDATA%`, UTF-8 без BOM).
4. Применение: `Nails-apply.bat` (UAC) или Exit + `Start.cmd`; ядро профиль
   на лету не перечитывает.
5. Проверка: `curl -x http://127.0.0.1:7890` (код, размер, время) и
   `--noproxy "*"` для сравнения.

Грабли (инцидент 20.11):

- **Не запускать KiberportalX из elevated-скрипта.** `Start-Process $App` из
  админского PowerShell поднимает GUI без ядра: порт 7890 закрыт, YouTube и AI
  отваливаются. Только `Start-Process explorer.exe "<exe>"` или `Start.cmd`.
- **После рестарта кита OpenCode теряет прокси.** Обязательно перезапускать его
  через `OpenCode-Kiberkit.bat` (ставит `HTTPS_PROXY=127.0.0.1:7890`).
  Apply-скрипты должны делать это сами в конце.
- Живой yaml — UTF-8 без BOM. Не править `Get-Content`/`Set-Content` без
  `-Encoding UTF8` (PS 5.1 испортит кириллицу в именах групп).
- `git show <tag>:file > file` в PowerShell пишет UTF-16 — восстанавливать
  файлы только через `git checkout <tag> -- path`.
- Если через прокси страница рвётся на части, а напрямую открывается целиком —
  это WARP-маршрут, правило должно идти в `DIRECT`.

## Связь между сессиями

Сессии OpenCode не видят друг друга. Рабочий мост — одноразовый `run` в чужую сессию:

```powershell
cd C:\OpenCode\ProxMox
& C:\Tools\opencode2\opencode.exe run --session ses_da0b77935ffe37yooJB0gRgUeq --format default "нужна инфраструктурная помощь: ..."
```

- `--session` — ID сессии-адресата; несуществующий ID создаёт новую сессию.
- Вызов синхронный: ответ приходит в stdout вызывающего, адресат получает обычный ход.
  Это полноценный ход модели: занимает время, расходует токены, требует сети.
- Запускать из каталога проекта адресата — сессия работает в своём рабочем каталоге.
- ID ищется там же: `opencode session list` (`--format json` для скриптов, `--max-count N`).
- Одна просьба — одно сообщение: что нужно, где, зачем, чем проверить.
  Секреты, пароли и приватные ключи не передавать.
- Длинное ТЗ — файлом в проекте-адресате (`docs/` или `handoff/`),
  в сообщении короткая ссылка на файл.
- Если ресурсы на Proxmox (VM сборки/эмулятор и т.п.) не отвечают — заказать их у Proxmox-сессии ses_da0b77935ffe37yooJB0gRgUeq: она поставит запуск/восстановление в очередь на выполнение; не пытаться чинить инфраструктуру из этой сессии.
- Инфраструктура (Proxmox, VM, сеть, WinRM) — только через Proxmox-сессию
  `ses_da0b77935ffe37yooJB0gRgUeq`; из этой сессии её не менять.
- Для обратной связи свой ID записывать в `SESSION_STATE.md` при старте сессии.
- При обновлении/выпуске сразу собирать и раскатывать все системы на все устройства (Windows-клиент/админка, Android-клиент/админка, сервер, сайт/манифесты, GitHub-релиз, хост и эмулятор) без дополнительного напоминания пользователя.
- Сервер: все версии обновлять только с бэкапом, валидацией (Caddy validate, py_compile, проверка API) и заранее продуманным планом отката. Минорные (некритичные) обновления можно применять самостоятельно по этой схеме; мажорные и любые потенциально опасные изменения (TLS/Caddy, миграции БД, AmneziaWG, пакеты/конфиги, массовые правила, переустановка/перезапуск сервисов, смена домена/портов) — только после отдельного согласия пользователя.
- Каждую версию перед сборкой/выпуском/раскаткой предварительно проверять тестами (`dotnet test`, CI-тесты; для серверных правок — `py_compile` и проверка API); без прохождения тестов версию не выпускать.

<!-- harness -->
Проект ведётся по харнессу.
Порядок работы: C:/Users/Paul/.config/opencode/docs/ai/harness/orchestrator.md.
Без утверждённого плана и профиля работа не начинается.
Если для проверки запускается локальный сервис — только на `127.0.0.1`, на фиксированном порту; после задачи его нужно остановить. Процесс, оставленный работать, считается дефектом.
Первый шаг: node C:/Users/Paul/.config/opencode/scripts/plan.mjs gate --plan "<project plan>".
