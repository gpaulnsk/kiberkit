# Полевой выезд: инструкция «от дома до дома»

Документ для себя. Описывает полный цикл: подготовка флешки → работа у клиента →
возврат и слияние. Все команды — PowerShell, копируются как есть.

Связанные файлы: `docs\FIELD-CYCLE.md` (кратко), `docs\PORTABLE-FIELD-PLAN.md`
(план и будущие версии), `docs\TG-PROXY.md` (Telegram-прокси).

---

## 0. Что понадобится

| Что | Зачем |
|---|---|
| Флешка ≥ 512 МБ (лучше 1 ГБ) | комплект ~146 МБ + отчёты + патчи |
| Ноутбук с Windows x64 | работать будем с него |
| Права администратора на ноутбуке | кит ставит службу и системный прокси |
| Доступ к клиентской сети (кабель/Wi-Fi) | именно её и проверяем |
| Телефон с интернетом (опционально) | резервный канал для OpenCode/связи |

Проверка перед выездом (на основном ПК):

```powershell
cd C:\Temp\!OpenCode-Киберпортал
git status --short          # должно быть пусто
git log --oneline -1
Get-Content VERSION          # 2.1.0+r372 (или новее)
python tools\verify_kit.py   # RESULT: PASS
```

---

## 1. Дома: собрать комплект

```powershell
cd C:\Temp\!OpenCode-Киберпортал
powershell -ExecutionPolicy Bypass -File tools\field\make_field_kit.ps1 -Client 22 -Out E:\kiber-field
```

`-Client 22` — номер слота клиента (см. `CLIENT-UPDATE.md`). Что появится:

```
E:\kiber-field\
├── project\            git-клон, ветка field/client22-<дата>
├── kit\                программа кита + КОНФИГ ТОЛЬКО client22
├── profile\client22\   копия профиля (для восстановления)
├── rules\base.yaml     правила маршрутизации — их правим в поле
├── reports\            сюда ляжет диагностика
├── patches\            сюда ляжет офлайн-патч, если не будет сети
├── FIELD-GUIDE.md      эта инструкция
├── README-FIELD.txt    короткая памятка
└── field.ps1  collect.ps1  bring_back.ps1
```

Проверка комплекта (2 минуты, обязательна):

```powershell
Get-ChildItem E:\kiber-field\kit\configs -Directory | Select Name   # ровно client22
findstr /I "preshared-key" E:\kiber-field\kit\configs\client22\profiles\*.yaml   # пусто
Get-ChildItem C:\Temp\!OpenCode-Киберпортал\kiberkit-client-distr\client-profiles\client22.zip | Select Length
```

⚠ На флешке **не должно быть** профилей других клиентов. Если есть — комплект
собран неправильно, пересобери.

Скопируй себе номер слота и client id (например, `client22`, `10.8.2.22`).

---

## 2. У клиента: запуск

1. Вставь флешку, открой `E:\kiber-field` в Проводнике.
2. Клик правой кнопкой по `field.ps1` → **«Выполнить с помощью PowerShell»**
   не подойдёт: нужен админ. Поэтому: `Win+X` → «Windows PowerShell (администратор)», затем:

   ```powershell
   cd E:\kiber-field
   powershell -ExecutionPolicy Bypass -File .\field.ps1
   ```

3. Скрипт печатает:
   - `admin: True` — права есть;
   - `client configs: 1 (client22)` — ровно один профиль;
   - `starting kit...`, затем `port7890=True`;
   - `route to VPS: <интерфейс>` — через какой интерфейс пойдёт трафик;
   - `READY`.

Если `admin: False` — перезапусти консоль от администратора.
Если `port7890=False` — смотри раздел 7 «Если что-то не так».

### Что проверить сразу (до правок)

```powershell
# 1. кит отвечает
curl.exe -x http://127.0.0.1:7890 -sS -L -m 20 -o NUL -w "opencode=%{http_code}`n" https://opencode.ai
curl.exe -x http://127.0.0.1:7890 -sS -L -m 20 -o NUL -w "rutracker=%{http_code}`n" https://rutracker.org/forum/index.php
curl.exe -x http://127.0.0.1:7890 -sS -L -m 20 -o NUL -w "dzen=%{http_code}`n" https://dzen.ru/

# 2. маршрут до VPS
Find-NetRoute -RemoteIPAddress 46.226.165.226 | Select-Object -First 1 InterfaceAlias

# 3. Telegram (если клиент им пользуется)
powershell -File tools\tg-proxy\tg-proxy.ps1 status
```

Ожидается: три `200` (или `30x`), маршрут — тот интерфейс, через который клиент
выходит в интернет.

---

## 3. Собрать доказательства до правок

Всегда собирай состояние **до** изменений — иначе не докажешь, что помогло.

```powershell
powershell -ExecutionPolicy Bypass -File .\collect.ps1
```

Появится `reports\field-<имя-ПК>-<дата>.zip` (5–10 КБ). Внутри:

| Файл | Что показывает |
|---|---|
| `summary.txt` | хост, ОС, админ, `HTTPS_PROXY` |
| `adapters.txt` | адаптеры, статус, скорость линка |
| `ipconfig.txt`, `metrics.txt` | IP, шлюз, метрики (кто главный канал) |
| `routes.txt` | таблица маршрутов (первые 40) |
| `dns.txt` | DNS-серверы по интерфейсам |
| `vps_route.txt` | через какой интерфейс идёт VPS |
| `ping_vps.txt`, `ping_1111.txt` | потери и задержки |
| `mtu.txt` | прохождение пингов 1472/1400/1200 |
| `proxy_checks.txt` | коды контрольных доменов через кит |
| `kit_processes.txt`, `services.txt` | живы ли ядро/служба |
| `events.txt` | ошибки Tcpip/Dhcp/NDIS за 2 дня |

Переименуй файл, чтобы было понятно: `reports\before-client22.zip`.

---

## 4. Диагностика на месте (что смотреть)

1. **Сайт не открывается / открывается частично**
   - через кит: `curl -x 127.0.0.1:7890 https://<домен>/` — код;
   - напрямую: `curl --noproxy '*' https://<домен>/` — код;
   - с VPS: `ssh root@46.226.165.226 "curl -sS -L -m 12 -o /dev/null -w '%{http_code}' https://<домен>/"`.
   Расшифровка: кит `000` + напрямую `200` → сайт не должен идти через VPN
   (нужен DIRECT); кит `000` + напрямую `000` + VPS `200` → нужен маршрут на VPS.

2. **Видео/картинки не грузятся** — почти всегда CDN на другом хосте.
   Открой сайт в браузере, F12 → Network → найди медиа-хост (например
   `webcam.myttk.ru`), проверь его тремя способами из п.1.

3. **Медленно, но работает** — смотри `ping_vps.txt` и `mtu.txt` из отчёта;
   при потерях — проверь кабель/роутер, при `mtu ok=False` для 1472 — MTU.

4. **Telegram** — `tg-proxy.ps1 status`: режим `vps`/`ws`, порты, доступность.

---

## 5. Правка маршрутизации (если нужно)

Правила живут в одном файле — `rules\base.yaml` (внутри `project\`).

1. Добавь правило в **начало** списка (порядок важен: первые правила выигрывают):

   ```yaml
   rules:
     - DOMAIN-SUFFIX,example.ru,DIRECT
     - DOMAIN-SUFFIX,cdn.example.com,ChatGPT-Швеция
   ```

   Группы: `DIRECT` (напрямую), `ChatGPT-Швеция` (через VPS), `WARP`.

2. Собери и примени:

   ```powershell
   cd E:\kiber-field\project
   python tools\build_profiles.py            # dry-run: посмотреть, что соберётся
   python tools\build_profiles.py --write    # staging build\profiles
   powershell -File tools\promote_profiles.ps1
   ```

   `promote` сам делает бэкап, проверяет конфиги, пересобирает раздачу и при
   ошибке откатывает всё назад. Ожидается `PROMOTE OK`.

3. Перезапусти кит, чтобы правила встали в ядро:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\apply_rutracker.ps1
   ```

   (нужен админ; в логе `C:\Temp\kiberportal-switch\rutracker.txt` ждём `allOk=True`).

4. Повтори проверки из раздела 2 и сравни с отчётом «до».
5. Собери отчёт «после»:

   ```powershell
   powershell -File .\collect.ps1
   Rename-Item reports\field-*.zip after-client22.zip
   ```

---

## 6. Возврат: упаковать и вернуть домой

Перед отъездом:

```powershell
cd E:\kiber-field
powershell -File .\bring_back.ps1              # коммит + push в исходный репозиторий
# или, если сети нет:
powershell -File .\bring_back.ps1 -Offline     # patches\0001-*.patch
```

Скрипт:
1. коммитит изменения в `project\` (ветка `field/client22-<дата>`);
2. пытается запушить в исходный репозиторий; если не вышло — пишет патч;
3. печатает, сколько отчётов готово.

Затем **обязательно** очисти флешку от приватных данных:

```powershell
powershell -File .\bring_back.ps1 -Clean
```

`-Clean` удаляет `profile\` и файлы из `reports\` (сами отчёты сначала скопируй
на ноутбук/в облако, если они нужны). Патчи в `patches\` остаются — они без ключей.

---

## 7. Дома: слить и выпустить обновление

```powershell
cd C:\Temp\!OpenCode-Киберпортал

# 1. забрать ветку/патч
git fetch origin
git log --oneline origin/field/client22-<дата> -3
git diff main origin/field/client22-<дата> -- rules/base.yaml

# 2. слить (если ветка)
git checkout main
git merge --no-ff origin/field/client22-<дата> -m "merge field/client22"

# либо, если патч:
git am patches\0001-field-routing-changes-*.patch

# 3. пересобрать профили и применить
python tools\build_profiles.py --verify
python tools\build_profiles.py --write
powershell -File tools\promote_profiles.ps1
python tools\verify_kit.py                 # RESULT: PASS

# 4. новая версия кита
#    VERSION → 2.1.<N>+r<кол-во правил>, запись в CHANGELOG.md
git add -A
git commit -m "feat(routing): field/client22 fixes"
git tag -a kiberkit-2.1.<N>-r<NNN> -m "field update client22"
git push hub HEAD:refs/heads/kiberportal/main
git push hub kiberkit-2.1.<N>-r<NNN>

# 5. отдать клиенту
#    kiberkit-client-distr\client-profiles\client22.zip (или весь kit, если обновлялся)
```

Отправь клиенту его `client22.zip` + две `tg://`-ссылки (VPS и локальный
ws-прокси), если он пользуется Telegram.

---

## 8. Если что-то не так

| Симптом | Что делать |
|---|---|
| `admin: False` | перезапустить PowerShell «от имени администратора» |
| `port7890=False` | закрыть кит (трей → выход), запустить `kit\Start.bat`, повторить; проверить `Get-Process KiberportalXCore` |
| Кит стартует, но всё `000` | `Find-NetRoute -RemoteIPAddress 46.226.165.226`; если маршрут через WARP/Portal WG — выключить его |
| `promote` упал | он сам откатил профили; посмотри `artifacts\promote-*.log`, исправь правило, повтори |
| Правила «не применились» | значит не было рестарта ядра: `tools\apply_rutracker.ps1` (админ) |
| OpenCode не установлен | правила всё равно правятся вручную: `rules\base.yaml` + `build_profiles.py` + `promote` |
| Нет интернета вообще | `collect.ps1` всё равно соберёт локальную диагностику; правки делать не на чем — фиксируй факты и уезжай |
| Нужно срочно вернуть всё как было | `git checkout kiberkit-2.0.0-r372-baseline -- rules\ tools\` + `promote_profiles.ps1`, либо `tools\rollback_profiles.ps1` |

---

## 9. Чеклист выезда (отмечай по ходу)

**Дома**
- [ ] `git status` чистый, `VERSION` актуален, `verify_kit` = PASS
- [ ] `make_field_kit.ps1 -Client N` отработал
- [ ] в `kit\configs` ровно один профиль, без `preshared-key`
- [ ] `FIELD-GUIDE.md` и `README-FIELD.txt` на флешке

**У клиента**
- [ ] `field.ps1` от админа → `READY`, `port7890=True`
- [ ] три контрольных домена = 200/30x
- [ ] `collect.ps1` → `reports\before-clientN.zip`
- [ ] диагностика по разделу 4 записана (что именно не работает)

**Правки**
- [ ] правило добавлено в `rules\base.yaml`
- [ ] `build_profiles.py --write` + `promote_profiles.ps1` → `PROMOTE OK`
- [ ] рестарт кита → `allOk=True`
- [ ] повторные проверки = 200, `collect.ps1` → `after-clientN.zip`

**Возврат**
- [ ] `bring_back.ps1` (или `-Offline`) → коммит/патч есть
- [ ] отчёты скопированы
- [ ] `bring_back.ps1 -Clean` → `profile` и `reports` очищены

**Дома**
- [ ] ветка/патч влиты в `main`
- [ ] `build_profiles --verify` + `promote` + `verify_kit` = PASS
- [ ] `VERSION`/`CHANGELOG` обновлены, тег поставлен и запушен
- [ ] клиенту отправлен его `clientN.zip` (+ ссылки Telegram)
