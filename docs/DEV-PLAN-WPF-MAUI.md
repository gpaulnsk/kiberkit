# План разработки WPF + MAUI и handoff

Дата: 12.12.2026. Проект: `C:\OpenCode\Kiberkit`.
Ветка: `feat/kiberkit-split` (HEAD — см. `git log`).

Этот файл — точка входа для новой сессии DeepSeek v4.1 flash.
Сначала прочитать его, затем `docs/SETUP-WPF-MAUI.md`,
`docs/MULTIPLATFORM-PROJECT.md`, `docs/ANDROID-APK-OPTIONS.md`.

## 1. Цель

Универсальный VPN-клиент для Windows и Android:

- серверная часть (`server/`, VPS, control API, AmneziaWG) **не меняется**;
- Windows-клиент и админка переписываются на **WPF .NET**;
- Android-клиент пишется на **.NET MAUI**;
- один GitHub-репозиторий, общий Core, общий серверный API;
- разработка, сборка и отладка — на VM `server2025` через WinRM;
- Proxmox/VM-инфраструктура — только через Proxmox-сессию.

## 2. Текущее состояние

### Сервер

- Python control plane `/api/v2/*`, `kkctl.py`, Caddy, systemd — работают.
- AmneziaWG data plane, 22 старых peer.
- Полный профиль: VPS + WARP, AI/RU/YouTube/Telegram, 19 rule-provider'ов.
- Пилот client4: PASS, после перезагрузки сайты и автозапуск работают.
- **Сервер не трогать.**

### Windows

- Живой PowerShell-клиент `C:\OpenCode\Kiberkit` — 0.1.4, client1.
- PowerShell-Киберкит и админка — reference implementation поведения.
- Не ломать их до PASS нового клиента.

### VM `server2025`

- Proxmox VM 100, IP `192.168.1.105`, WinRM HTTP 5985.
- 8 vCPU, 16 ГБ RAM, C: 220 ГБ, свободно ~150 ГБ.
- Windows Server 2025 Datacenter 24H2, GUI.
- Hyper-V/WHPX включён, `hypervisorlaunchtype Auto`; WHPX usable.
- VS 2026 Community 18.13.
- .NET SDK 11.0.101.
- MAUI workloads: android, maui-windows, ios, maccatalyst.
- Android SDK: platforms 36/37.0, build-tools 36.1/37, NDK 29,
  emulator 37.3.10, system image API 36, AVD `kk-api36`.
- JDK 21.0.13.1.
- Go 1.27.5 + gomobile.
- Пустые WPF и MAUI Android проекты собираются.
- Android Studio не установлена; .NET 10 SDK отдельно не ставился.

### Доступ

- Модуль WinRM: `C:\OpenCode\ProxMox\modules\Kiberkit.WinRM.psm1`.
- Инструкция: `C:\OpenCode\ProxMox\handoff\WINRM.md`.
- Учётка: `WIN-7CESU7CLF6J\OpenCode-Admin`; пароль в DPAPI,
  `C:\OpenCode\ProxMox\secrets\winrm-cred.xml`, не печатать.
- Proxmox-сессия: `ses_da0b77935ffe37yooJB0gRgUeq`.
- Запрос инфраструктурной помощи:
  ```powershell
  cd C:\OpenCode\ProxMox
  & C:\Tools\opencode2\opencode.exe run --session ses_da0b77935ffe37yooJB0gRgUeq --format default "нужна инфраструктурная помощь: ..."
  ```

## 3. Решения

- **WPF + MAUI**, пробуем C#-only. Если MAUI Android нестабилен —
  переходим на Kotlin/Compose; сервер/API/профиль не меняются.
- **.NET 11** для MVP (установлен VS 2026). Если нужен LTS .NET 10 —
  поставить SDK 10 + MAUI workload отдельно до публичного релиза.
- **Android-ядро:** сначала проверить полный mihomo-профиль через
  CMFA/mihomo на AVD. Если AmneziaWG + MASQUE + rule-providers не
  работают — клиентский адаптер AmneziaWG/WireGuard, без изменения
  сервера.
- **Порядок:** Core → WPF-админка → WPF-Киберкит → Android MAUI → CI → pilot.
- **Два UI:** WPF XAML и MAUI XAML не разделяются; общая только логика.
- **Никаких секретов** в git/логах; тестовые ключи только фиктивные.
- **Не менять** `server/`, Proxmox, другие VM, client4 и старый кит.

## 4. Структура

```
src/Kiberkit.Core/          # модели, JSON, HTTP, профиль, диагностика
src/Kiberkit.Core.Windows/  # WinINet, реестр, mihomo.exe, автозапуск
src/Kiberkit.Core.Android/  # VpnService, foreground, Keystore, JNI
src/Kiberkit.Windows.Wpf/   # WPF-клиент
src/Kiberkit.Admin.Wpf/     # WPF-админка
src/Kiberkit.Android.Maui/  # MAUI Android
tests/Kiberkit.Tests/       # xUnit
```

Старые `Kiberkit/`, `admin/`, `shared/`, `server/` не перемещать до PASS.
`Core` не должен ссылаться на Windows/Android API; платформенное — в
`Core.Windows`/`Core.Android`.

## 5. Правила для DeepSeek

1. Одна задача → одна проверка → один commit.
2. Перед задачей читать PowerShell reference, не выдумывать поведение.
3. Не переходить дальше при красном тесте.
4. Максимум 3 попытки исправить ошибку; дальше — стоп, логи, отчёт.
5. Не менять сервер/Proxmox; при необходимости — запрос в Proxmox-сессию.
6. Не коммитить ключи, токены, профили, логи.
7. После этапа обновлять `PROGRESS.md`, делать commit.
8. C: <30 ГБ — остановиться и сообщить.
9. Не переустанавливать toolchain без причины.
10. Все проверки — командами, не «на глаз».

## 6. Фазы и проверки

### Фаза 0. Среда и solution

- [ ] Проверить WinRM, toolchain, AVD, `adb`.
- [ ] Организовать синхронизацию host ↔ VM:
  - `Copy-Item -ToSession` через WinRM; или
  - git bundle/SMB-шара через Proxmox-сессию.
- [ ] Создать `Kiberkit.sln`, пустые проекты, ссылки.
- [ ] Собрать WPF и MAUI Android.
- [ ] Commit `chore: add solution skeleton`.

**Gate:** все пустые проекты собираются; AVD запускается; код
синхронизируется.

### Фаза 1. Core

- [ ] Модели, JSON, settings, enrollment, profile v2, diagnostics.
- [ ] HTTP-клиент API v2.
- [ ] Парсер профиля и `__KK_LOCAL_KEY__`.
- [ ] xUnit-тесты на фикстурах без ключей.
- [ ] `dotnet test`.

**Gate:** тесты зелёные, Core без платформенных API.

### Фаза 2. WPF-админка

- [ ] Обзор, заявки, клиенты, сервер, отчёты, проверка.
- [ ] approve/reject/reprofile/revoke.
- [ ] «Разрешить изменения» + подтверждение.
- [ ] SSH.NET/`ssh.exe` к `kkctl.py`.
- [ ] Тема `DESIGN.md`.

**Gate:** паритет с PowerShell-админкой; тестовая заявка проходит;
боевые клиенты не затронуты.

### Фаза 3. WPF-Киберкит

- [ ] Прокси WinINet, автозапуск, процесс mihomo, health/pid, runtime YAML,
      ACL ключа.
- [ ] UI/трей, профиль, подключение, настройки, логи, диагностика,
      enrollment.
- [ ] Updater.
- [ ] Перезагрузка/автозапуск/откат.

**Gate:** VPN и системный прокси работают на VM; старый клиент не сломан.

### Фаза 4. Android MAUI

- [ ] Пустой MAUI APK ставится на AVD.
- [ ] `VpnService`, foreground, notification, TUN fd, JNI/gomobile,
      Keystore.
- [ ] Enrollment API v2.
- [ ] Полный профиль или fallback AmneziaWG; сервер не менять.
- [ ] Always-on, per-app, DNS/IPv6, kill switch.
- [ ] targetSdk 36, APK/AAB, keystore.

**Gate:** APK на AVD, сервер видит handshake, сайты открываются;
`adb logcat` без ошибок VpnService. При нестабильности после 3 циклов —
Kotlin/Compose.

### Фаза 5. CI/E2E

- [ ] GitHub Actions: Windows build/test, Android build, Core tests.
- [ ] Артефакты: Windows zip, APK/AAB, SHA256SUMS.
- [ ] E2E: сервер + Windows + Android + админка, тестовые peer.
- [ ] Проверить старый PowerShell-клиент.

### Фаза 6. Pilot/откат

- [ ] Windows VM/машина, Android AVD + телефон.
- [ ] VPN, DNS, прокси, reboot, always-on, battery.
- [ ] Откат на PowerShell/старый профиль.
- [ ] Документация.

### Фаза 7. GitHub/подпись

- [ ] По `docs/GITHUB-PUBLISHING.md`.
- [ ] Windows SignPath позже; Android keystore/Play.
- [ ] Публикация после стабильного pilot.

## 7. Первые 10 действий новой сессии

1. Прочитать этот файл и `docs/SETUP-WPF-MAUI.md`.
2. Проверить WinRM, `dotnet`, `adb`, AVD.
3. Проверить свободное место C: (норма >30 ГБ).
4. Организовать синхронизацию кода host ↔ VM.
5. Создать ветку `feat/wpf-maui`.
6. Создать solution и пустые проекты.
7. Собрать WPF и MAUI Android.
8. Commit skeleton.
9. Начать `Kiberkit.Core` с моделей и профиля.
10. Добавить тесты и обновить `PROGRESS.md`.

## 8. Тестовая матрица

| Площадка | Проверки |
|---|---|
| VM server2025 | WPF build, VPN, proxy, autostart, admin |
| AVD kk-api36 | MAUI APK, VpnService, UI, logcat |
| Физический Android | always-on, per-app, battery, reboot |
| Linux VM kk-android (.110) | основной эмулятор: ATD API 35, boot 30 с, APK, VpnService, logcat |
| Сервер | regression старых клиентов, тестовые peer |

## 9. Стоп-условия

- C: <30 ГБ.
- Нужно менять сервер/Proxmox/другие VM.
- MAUI VPN нестабилен после 3 исправлений.
- Полный профиль не работает и fallback невозможен.
- Потеря WinRM/доступа к VM.
- Секреты в git/логах.

## 10. Промпт для новой сессии

```text
Прочитай docs/DEV-PLAN-WPF-MAUI.md, docs/SETUP-WPF-MAUI.md и
docs/MULTIPLATFORM-PROJECT.md. Работаем в C:\OpenCode\Kiberkit.
Начни с Фазы 0: проверь WinRM/toolchain/AVD, организуй синхронизацию
кода с VM server2025, создай solution и пустые WPF/MAUI проекты,
собери их и сделай commit skeleton. Сервер, Proxmox и client4 не трогай.
При инфраструктурной необходимости пиши в Proxmox-сессию
ses_da0b77935ffe37yooJB0gRgUeq.
```
