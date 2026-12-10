# Киберкит: handoff после этапов 1–5 и пилота 0.2.0

Дата: 10.12.2026. Репозиторий: `C:\OpenCode\Kiberkit-Mini`.
Ветка: `feat/kiberkit-split`. HEAD на момент handoff: `d9d121f`.
Рабочее дерево чистое, ветка запушена в `hub`.

## 1. Что это за проект

Разделение Киберкита на:

- **Киберкит Мини** — клиент на Windows, без службы/UAC, системный прокси,
  профиль/ключи, enrollment, диагностика;
- **Киберкит Админ** — локальное WinForms-приложение владельца: заявки,
  approve/reject, клиенты, revoke, отчёты, проверки ресурсов;
- **Сервер** — существующий AmneziaWG data plane на VPS + новый control
  plane v2 для заявок, выдачи профилей и отчётов.

Старый Киберкит и Киберпортал пока не удаляются. Основной канал Mini
остаётся 0.1.4; новый клиент публикуется отдельным пилотным каналом.

## 2. Где что лежит

| Что | Путь |
|---|---|
| Исходники | `C:\OpenCode\Kiberkit-Mini` |
| Рабочий (живой) Mini | `C:\OpenCode\KiberkitMini` |
| Админка | `C:\OpenCode\Kiberkit-Mini\admin` |
| Клиент | `C:\OpenCode\Kiberkit-Mini\mini` |
| Серверный control plane | `C:\OpenCode\Kiberkit-Mini\server` |
| Общие контракты | `C:\OpenCode\Kiberkit-Mini\shared` |
| План | `C:\Users\Paul\.opencode\plan\kiberkit-split-plan.md` |
| Build-промт | `C:\Users\Paul\.opencode\plan\kiberkit-build-prompt.md` |
| Пилот client4 | `C:\OpenCode\Kiberkit-Mini\docs\MINI-PILOT-CLIENT4.md` |
| Enrollment | `C:\OpenCode\Kiberkit-Mini\docs\MINI-ENROLLMENT.md` |
| Proxy safety | `C:\OpenCode\Kiberkit-Mini\docs\MINI-PROXY-SAFETY.md` |

## 3. Версии и каналы

- **Рабочий Mini на этой машине:** 0.1.4, профиль `client1`,
  системный прокси `1 / 127.0.0.1:7890`. Живой runtime **не обновлён**
  до 0.2.0 специально.
- **Исходники:** 0.2.0 (пилот).
- **Основной канал:** `https://kiberkit.duckdns.org/mini/latest-mini.json` =
  0.1.4, sha `222B3128…79EB15`.
- **Пилотный канал:** `https://kiberkit.duckdns.org/mini/pilot/` = 0.2.0,
  payload sha `D8FCFC75…2BE8`; архив client4 sha
  `781E0327…0CF0`, размер `23 516 889`.
- **Короткая ссылка для клиента:** `https://kiberkit.duckdns.org/c4`
  (redirect на `/mini/pilot/c4.zip`); внутри корень `START.cmd`,
  `DIAGNOSTICS.cmd`, `README.txt`, `payload`.

## 4. Сервер (VPS 46.226.165.226)

Data plane не менялся:

- контейнер `amnezia-wg` на `amnezia-awg2:latest`;
- UDP `51821`, сеть `10.8.2.0/24`, сервер `10.8.2.2`;
- 22 старых peer на момент handoff; client1/client3–22 не трогались.
- Пилот client4 уже **approved**: `client_e35b58b47d71fcb7`, слот `98`,
  `10.8.2.98`; старый peer `10.8.2.4` сохранён.

Добавлен control plane:

- `/opt/kiberkit-control/kk_control.py` — Python stdlib, loopback `8098`;
- `/opt/kiberkit-control/kkctl.py` — админский CLI;
- `/opt/kiberkit-control/profile.template.yaml` — минимальный профиль
  (`VPS-NODE` + группа `VPS`, `MATCH,VPS`, `__KK_LOCAL_KEY__`);
- `/opt/kiberkit-control/config.json`, `control.db`, `admin.token` (600);
- systemd `kit-control.service` — active/enabled;
- Caddy `/etc/caddy/Caddyfile`: публичные
  `/api/v2/request*`, `/api/v2/state`, `/api/v2/report` → 8098;
  `/api/*` старый → 8099;
  `/api/v2/admin/*` наружу не публикуется;
- Caddy-бэкап и патчер: `server/patch_caddy.py`, `server/deploy_vps.sh`.

Проверено: заявка → pending → approve слота 98 → профиль без приватного
ключа → peer `10.8.2.98/32` → revoke → peer исчез, старые 22 peer целы.
State/report endpoints проверены; `/api/v2/admin` снаружи 404.

## 5. Клиент 0.2.0

Добавлено:

- `mini/Enroll-Mini.cmd`, `mini/bin/enroll-window.ps1` — окно заявки;
- `mini/bin/enroll-lib.ps1` — keygen, request, polling, установка профиля,
  pending bootstrap, диагностика;
- `mini/bin/kk-keygen.exe` — Go-бинарник, собирается
  `tools/build_keygen.ps1`; исходник `shared/keygen`;
- `mini/bin/send-diagnostics-v2.ps1`, `mini/Diagnose-V2.cmd`;
- `mini/bootstrap/warp.yaml` — реальный WARP-профиль (gitignored);
  генератор `tools/make_bootstrap_profile.ps1`;
- профиль v2 без приватного ключа: `private-key: __KK_LOCAL_KEY__`,
  ключ в `data/wg-private.key`;
- `data/features.json` включает `profile.v2` при enrollment;
- бэкап старого профиля перед установкой:
  `backups\profile-before-enroll-<name>-<timestamp>`.

Проверено на временных копиях:

- pending: gstatic 204, YouTube 200 через WARP;
- approved: gstatic 204, ChatGPT 200 через VPS;
- profile v2 содержит placeholder/IP и не содержит реального private-key;
- системный прокси хоста не менялся;
- обновление 0.1.4 → 0.2.0 с пилотного канала: UPDATED, configs/settings
  сохранены, bootstrap/keygen/enrollment на месте.

## 6. Админка

`admin\Start-Admin.cmd`.

- Обзор: локальный Mini, VPS, клиенты, pending, версии.
- Заявки: pending/approved/rejected; approve с необязательным слотом
  (пусто = авто), reject.
- Клиенты: legacy-реестр + control API, колонка Source; revoke только
  control.
- Отчёты: старый inbox + `/api/v2/admin/reports`.
- Проверка: URL через `127.0.0.1:7890` и напрямую.
- Запись включается галочкой «Разрешить изменения»; действия с
  подтверждением. Admin-токен остаётся на VPS, админка зовёт `kkctl` по SSH.

Проверены approve/reject/revoke и отчёты через `Get-AdminControl*`.

## 7. Что осталось сделать

1. **Реальный пилот client4 — заявка уже approved.** На client4 открыть
   `https://kiberkit.duckdns.org/c4`, распаковать `c4.zip`, запустить
   `START.cmd`. Если старый Киберпортал держит `7890`, один раз запустить
   `https://kiberkit.duckdns.org/stopold` (`STOP-OLD.cmd`, UAC), затем
   снова `START.cmd`. Старое ядро и tray закрываются, сохранённая заявка
   подхватывается сразу, профиль ставится автоматически.
   Проверить ChatGPT/Gemini/YouTube, Avito, AliExpress, Telegram,
   системный прокси, перезагрузку.
2. После PASS: сохранить отчёт в `docs`, удалить/отозвать старый peer
   client4 `10.8.2.4` только по решению владельца.
3. Полная маршрутизация выдаваемого профиля: сейчас серверный шаблон
   минимальный `MATCH,VPS`; нужен полноценный профиль с правилами.
4. Выбор профиля/сервера в админке (сейчас один шаблон).
5. После пилота — миграция остальных клиентов и только затем stage 7:
   вывод старого кита/Киберпортала, удаление старых профилей.
6. При необходимости — персональные WARP-идентичности и endpoint-ротация
   (сейчас bootstrap общий, TTL-ротация не включена).
7. Обновление AmneziaWG — отдельная ручная задача; data plane не
   автообновляется.

## 8. Важные грабли

- Не запускать `Start-Mini.cmd`/`KiberkitMini.ps1` из elevated-скрипта:
  GUI поднимется без ядра. Только explorer/Start.cmd.
- После рестарта живого кита OpenCode перезапускать через
  `OpenCode-Kiberkit.bat` (HTTPS_PROXY=7890).
- `mini/bootstrap/warp.yaml` содержит WARP-ключи, в git не попадает;
  собирать `tools/make_bootstrap_profile.ps1`, иначе pending/WARP не
  заработает.
- `Pilot-Client4.cmd`/install-pilot останавливает старый Mini и убивает
  старый трей; это ожидаемо, профиль и данные сохраняются.
- `python` на этой машине отсутствует: Python-генераторы
  (`tools/make_mini_launchers.py`, `tools/make_mini_site.py`) не запустятся;
  `make_mini_zip.ps1`/PowerShell-сборка и серверный Python на VPS работают.
- Admin API только loopback/SSH; не публиковать `/api/v2/admin`.
- Основной `latest-mini.json` не обновлять на 0.2.0 до PASS пилота.

## 9. Команды

```powershell
# git
git -C C:\OpenCode\Kiberkit-Mini status
git -C C:\OpenCode\Kiberkit-Mini log --oneline -6

# админка
C:\OpenCode\Kiberkit-Mini\admin\Start-Admin.cmd

# пилотный пакет
C:\OpenCode\Kiberkit-Mini\tools\make_mini_zip.ps1 -OutDir .\artifacts\mini-pilot -BaseUrl https://kiberkit.duckdns.org/mini/pilot/latest/
C:\OpenCode\Kiberkit-Mini\tools\make_pilot_client4_zip.ps1

# сервер
ssh root@46.226.165.226 "systemctl is-active kit-control.service caddy; docker exec amnezia-wg awg show wg0 | grep -c '^peer:'"
ssh root@46.226.165.226 "python3 /opt/kiberkit-control/kkctl.py requests"
```

## 10. Секреты

Значения не записаны в этот файл. Места хранения:

- `C:\OpenCode\Kiberkit-Mini\SECRETS.local.md` (gitignored);
- `/opt/kiberkit-control/admin.token` на VPS (600);
- `/opt/amnezia/wg0.conf` (600);
- `mini\bootstrap\warp.yaml` (gitignored);
- `mini\configs\*\token.txt`, `device-token.txt` (gitignored).
