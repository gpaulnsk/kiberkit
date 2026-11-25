# HANDOFF — КИБЕРПОРТАЛ // X

Дата: 21.11.2026. Проект: `C:\Temp\!OpenCode-Киберпортал` (git, ветка `main`,
hub `kiberportal/main`). Версия кита: **3.10.51**. Сайт:
`https://kiberkit.duckdns.org` (отдаёт 3.10.51).

Это первое, что читать в новой сессии. Журнал — `PROGRESS.md`, план
автоматизации — `docs\AUTOMATION-PLAN.md`, инструкция клиента —
`docs\CLIENT-GUIDE-RU.md`, полевой тест — `docs\FIELD-TEST-2026-11-19.md`.

## 1. Что работает

| Компонент | Состояние |
|---|---|
| Кит 3.10.51 | корень чистый: `KiberportalX`, `configs`, `noprofile`, `Start.cmd`, `Diagnostics.cmd`, `update.bat`, `Uninstall.bat`, `README.md`, `bin\` |
| Сайт | `https://kiberkit.duckdns.org` — 3.10.19, 374 правила, `/latest/`, `/archive/` |
| Запуск | `Start.cmd` → `bin\Start-All.ps1` (UAC внутри Start-All), копирует профиль в `%APPDATA%`, запускает приложение через explorer; если службы нет — создаёт `sc create` и запускает с правами |
| Обновление | `update.bat` (UAC): сайт → sha256 → резервная копия → замена (configs сохраняются) → запуск; **не откатывает файлы**, если кит не стартовал |
| Ошибки | автоотчёт на `/api/report` (support-токен `bin\support-token.txt`, 5/час): версия, служба, `core_running`, порт, профили, prefs, хвосты `console.log`/`start.log`/логов приложения |
| Деинсталлятор | русский, один вопрос про профиль, чистит старые следы; лог удаляется при успехе |
| Учёт | `clients.py list/monitor/stats/sync/share/unshare/issue`; серверный `kit-wg-monitor.timer` → `/opt/kit-wg-state.json` |
| Выдача | `/p/<token>/clientN.zip` + одноразовый код `/get`; ручной zip тоже работает |

## 2. Где остановились (полевой тест, ПК Tanya)

Тестовый ПК: `DESKTOP-S89JN73`, Windows 10/11 x64. Кит поставлен заново
после полного удаления (служба была удалена). Профиля в `configs\` нет —
проверяется **беспрофильный режим** (WARP-only).

Факты из автоотчётов:

| Проверка | Значение |
|---|---|
| Версия | 3.10.15 / 3.10.16 |
| Служба `KiberportalXHelperService` | **Running** |
| Приложение `KiberportalX.exe` | **Running** |
| Ядро `KiberportalXCore.exe` | не запущено (`core_running` в 3.10.16 отсутствует, порт закрыт) |
| Порт 7890 | **False** |
| Профиль в `%APPDATA%` | `1791922948349.yaml` + `providers` (noprofile) |
| `currentProfileId` | `1791922948349` — совпадает с файлом |
| CONNECT в приложении | включён, но «Статус подключения… Остановлено» |
| Логи приложения | короткий список публичных HTTP-прокси (сканирование), ошибок ядра нет |

Вывод: приложение и служба живы, но mihomo-ядро не поднимается —
порт 7890 не слушает. Беспрофильный режим на этом ПК пока не работает.
Профиль `client4` ещё не проверяли.

### Причина (найдена 21.11, кит 3.10.20)

`shared_preferences.json` в ките снят с машины владельца и содержал
**`flutter.is_vpn_running: true`** (и `support_dialog_launch_count: 29`).
Start-All копировал этот файл клиенту при каждом запуске, поэтому на свежей
установке приложение считало, что VPN уже поднят, и не запускало ядро:
CONNECT включён, статус «Остановлено», порт 7890 закрыт.

Исправление в 3.10.20:

- во всех 21 `shared_preferences.json` кита сброшены `is_vpn_running`,
  `is_tun_running`, счётчики support-диалога, `masque_last_generate_at_ms`
  (чтобы WARP-ключи генерировались на каждом устройстве свои);
- Start-All больше **не перезаписывает** prefs при каждом старте (только
  если файла нет) и перед запуском принудительно ставит
  `is_vpn_running=false`, `is_tun_running=false`;
- автоотчёт дополнительно сканирует `%APPDATA%\kiberportal\KiberportalX`.

Профиль noprofile при этом остаётся WARP-only: 6 masque-узлов, без VPS.
Ядро `KiberportalXCore.exe` — обёртка над unix-сокетом приложения,
CLI-проверки конфига (`-t`) у неё нет.

### Диагностика 3.10.23

`bin\helper-probe.ps1` опрашивает службу напрямую: ping по HMAC, сверка
с SHA256 ядра, `helper.logs`. На рабочей машине ping = хеш ядра, лог
отдаётся. `Ensure-Service` при неудачном ping один раз перезапускает
службу; автоотчёт несёт поле `helper_probe`.

### Корень найден (3.10.22)

Ядро запускает **служба**, а не GUI: на рабочей машине `KiberportalXCore.exe`
— дочерний процесс `KiberportalXHelperService` (session 0). Служба bett_box
принимает команды только при трёх переменных в своём реестре:
`HELPER_AUTH_KEY=<64 hex>`, `HELPER_SERVICE_NAME`, `HELPER_PIPE_NAME`.
`sc create` из кита их не задавал → «helper requests will fail auth» →
CONNECT ничего не делает, `core_running=False`.

3.10.22: `Ensure-Service` сам пишет эти значения (ключ 32 байта, если
валидного нет), перезапускает службу при изменении и только потом запускает
приложение. GUI берёт ключ из реестра при старте.

### Дополнение 3.10.21

Автоотчёт 3.10.19 подтвердил: `app_running=True`, **`core_running=False`**,
порт закрыт. Причина повторного сбоя — Start-All видел уже запущенное
приложение (его поднял `update.bat`) и ничего не делал. В 3.10.21:
если приложение работает, а порт 7890 не открылся за 20 с, кит закрывает
его и запускает заново — уже со сброшенными флагами.

## 3. Следующие шаги (по порядку)

1. **Обновить тестовый ПК до 3.10.30** (`update.bat`): сброс флагов
   «VPN уже запущен», перезапуск приложения без туннеля, prefs больше
   не перезаписываются, в автоотчёт добавлен `core_running`.
2. **Проверить с реальным профилем**: положить `client4` в `configs\`,
   запустить `Start.cmd`, подождать 60–90 с.
   - Если `порт 7890: True` и на сервере появился handshake слота 4 —
     проблема только в `noprofile`, кит и профиль рабочие.
   - Если и с профилем порт закрыт — смотреть автоотчёт 3.10.19 (там
     `core_running` и логи приложения) и `bin\console.log`.
3. **Если профиль работает, а noprofile нет**: сравнить `noprofile` и
   `client22` (группы, DNS, провайдеры правил), проверить, не требует ли
   приложение wireguard-узел для запуска ядра. Возможное решение — генерировать
   `noprofile` с фиктивным wireguard-узлом на несуществующий адрес (DIRECT),
   либо явно запускать ядро из приложения.
4. После стабилизации — опубликовать кит и обновить `HANDOFF`.

## 4. Ключевые файлы

| Файл | Роль |
|---|---|
| `rules\base.yaml` | единственный источник правил (374) |
| `tools\build_profiles.py` | staging-сборка (`--write`, `--verify`) |
| `tools\promote_profiles.ps1` | применение + автооткат + пересборка раздачи |
| `tools\publish_release.ps1` | публикация, `latest.json`, `index.html` |
| `tools\clients.py` | реестр и CLI (`data\clients.json`, gitignore) |
| `tools\vps\report_api.py` | API отчётов и support-токен |
| `kiberkit\bin\Start-All.ps1` | лаунчер: UAC, профиль, служба, запуск, автоотчёт |
| `kiberkit\bin\update-kit.ps1` | загрузка (прогресс-бар), замена, откат |
| `kiberkit\bin\ru.txt`, `uninstall-ru.txt` | русские тексты (UTF-8) |
| `kiberkit\bin\support-token.txt` | токен автоотчётов (в архиве, лимит 5/час) |
| `SECRETS.local.md` | VPS, DuckDNS, ключи (gitignore) |

## 5. Проверки (факт на 21.11)

```
python tools\verify_kit.py            -> RESULT: PASS
python tools\build_profiles.py --verify -> 20 built, 0 problem(s)
https://kiberkit.duckdns.org/latest.json -> 3.10.51
support endpoint (тест)               -> 200, support-TEST-PC-*.json
```

VPS: `kit-api` active, `/opt/kit-support-token.txt` (600), службы Telegram
и `kit-wg-monitor.timer` работают.

## 6. Команды

```powershell
cd C:\Temp\!OpenCode-Киберпортал
python tools\verify_kit.py
python tools\build_profiles.py --write
powershell -File tools\promote_profiles.ps1
powershell -File tools\publish_release.ps1
python tools\clients.py monitor
python tools\clients.py stats
python tools\clients.py share --slot N --ttl 7d --downloads 3 --apply
```

## 7. Грабли (проверено)

- **`.ps1` только ASCII**: русские строки-запасные в коде ломают PS 5.1
  (уже дважды ловили). Русский — только в `bin\*.txt` (UTF-8) через
  `ru-lib.ps1`/`msg.ps1`.
- **Корень кита**: скрипты в `bin\`, корень — только запуск/обслуживание.
  Старые пути (`Start.bat --check`, `report-*.json` в корне) устарели.
- **Служба**: после полного удаления `KiberportalXHelperService` отсутствует;
  `Start-All` создаёт её через `sc create` из `KiberportalX\KiberportalXHelperService.exe`.
- **Обновление**: `update-kit` останавливает службу перед заменой/откатом;
  при неудачном старте файлы не откатываются.
- **Автоотчёт**: client может не присылать логи — отчёт уходит сам; токен
  в `bin\support-token.txt`.
- **PowerShell 5.1**: `$PSScriptRoot` не в `param()`; `"root@${Vps}:/path"`;
  `.bat` — CRLF; `latest.json` без BOM.
- **Окно запуска**: Start.cmd синхронный, UAC запрашивает Start-All;
  приложение стартует через explorer (не из консоли), окно можно закрывать.

## 8. Состояние на 24.11 (утро)

- **Решение:** ядро **v1** (GOAMD64=v1) остаётся постоянным — надёжность
  важнее скорости. Вендорское v3 не используем: тестовый Celeron G540
  без AVX2, на нём v3 не стартует.
- **Второй UAC закрыт** в 3.10.45: причина — `schtasks /Create` задачи
  «КИБЕРПОРТАЛ // X» при старте приложения. Выключен `appSetting.autoLaunch`
  внутри `flutter.config` (21 prefs + живые prefs через Start-All).
- Тестовый ПК на 3.10.45: туннель работает, UAC один, YouTube грузится
  через WARP; `runas` в логе приложения больше нет.

## 9. Незакрытые хвосты

- [x] Беспрофильный запуск: ядро v1 (ревизия вендора) запускается, порт 7890 открыт (3.10.30).
- [ ] `client4` и handshake слота 4 — **подключён 24.11**, трафик 4,1 МБ.
- [ ] Следующий билд: отвязка профиля (`clients.py unbind --slot N`) и
  `release` при штатном выходе; админ-обход `bin\allow-shared.txt` уже есть.
- [ ] Обкатать `Diagnostics.cmd` на живом клиенте после стабилизации.
- [ ] `amnezia-dns` на VPS — `unhealthy` (на Clash не влияет).
- [ ] Подпись exe (SmartScreen) — отложено, нужен бюджет.

## 10. Состояние на 23.11 (вечер)

- Минимальные требования кита: **Windows 10/11 x64**, любой x86-64;
  AVX/AVX2 не требуется (ядро v1). Win7/8.1 и 32-бит не поддерживаются.

- Кит 3.10.30 работает на тестовом ПК: ядро v1 (точная ревизия вендора)
  запускается на Celeron G540, служба принимает его (helper пропатчен),
  приложение показывает «Работает», порт 7890 открыт.
- Через кит: `www.youtube.com` = 200, `opencode.ai`/`dzen.ru`/`ya.ru`/`vk.com`/
  `telegram.org`/`github.com` = 200. На рабочей машине страница видео YouTube
  через кит = 200 (1,5 МБ), превью = 200.
- Chrome/YouTube: **решено 23.11** — в браузере стоял бесплатный неработающий
  VPN; после удаления кит грузит YouTube через WARP нормально.
- 3.10.31: обновление больше не запускает приложение само — запуск делает
  один `Start-All` после проверки службы; UAC теперь один.
- Бинарники `kiberkit\KiberportalX` (ядро v1 + патченный helper) в git не
  хранятся; актуальная пара — в опубликованном архиве 3.10.30.

## 11. Предпочтения пользователя

- Русский, коротко, с числами и фактическими сигналами.
- Действия с UAC — отдельным блоком **ТРЕБУЕТСЯ ДЕЙСТВИЕ ЧЕЛОВЕКА**.
- Клиент не запускает команды и не присылает файлы: всё автоматически
  (автоотчёт, ярлыки, обновление).
- Состояние держать в файлах (`HANDOFF.md`, `PROGRESS.md`), а не в контексте.
