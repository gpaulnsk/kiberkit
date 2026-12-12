# Разбор незавершённой загрузки AVD `kk-api36`

Дата: 12.12.2026. Отдельная задача от Фазы 0 (см. `docs/DEV-PLAN-WPF-MAUI.md`).
Блокирует только проверку MAUI APK на эмуляторе (Фаза 4); сервер и Windows-клиент не затрагивает.

## Симптом

- `emulator -avd kk-api36 -no-window ...` стартует, процесс `qemu-system-x86_64-headless` жив.
- adb видит `emulator-5554`, но сначала `offline`, затем `device`; `getprop ro.product.model`
  отвечает `sdk_gphone64_x86_64`.
- `getprop sys.boot_completed` остаётся пустым через 14 минут; `uptime` растёт,
  load average 6–8, `zygote64` занимает ~73% CPU.
- `-wipe-data` не помог; lock-файлы после force-kill удалены.

## Что уже известно

- WHPX: `emulator -accel-check` — installed and usable; log: `WHPX on Windows 10.0.26100 detected`.
- Образ: `system-images\android-36\google_apis\x86_64`, AVD 4 vCPU, 2 GB (поднято до 2.5 GB).
- Эмулятор 37.3.10, Windows Server 2025 в Proxmox (AMD, nested).
- adb-сервер, запущенный внутри WinRM-сессии, умирает вместе с ней — это отдельный
  артефакт наблюдения, не причина зависания.

## Гипотезы

1. **H1. Очень медленный первый boot** (dex2oat/art) в nested WHPX — нужно больше времени.
2. **H2. Гость завис в zygote/system_server** из-за несовместимости образа API 36 с эмулятором.
3. **H3. WHPX-дефект nested-виртуализации**: kernel panic или остановка на раннем этапе.
4. **H4. Битый userdata** после прошлых force-kill (проверено wipe-data — не помогло).
5. **H5. Ограничение окружения**: запуск без рабочего стола/сессии (headless, session 0).

## План

1. Запустить эмулятор с `-show-kernel` и логом в файл; снять kernel log.
2. Если гость доступен по adb — снять `init.svc.*`, `logcat -b crash`, наличие
   `system_server`, `dmesg` (через `adb root`, если доступно).
3. По результату: устранить причину (флаги/образ/настройки AVD) либо зафиксировать
   вердикт «эмулятор в этой VM непригоден» и перейти на физический телефон.
4. Проверка: `sys.boot_completed=1` и работа `pm list packages` в течение 5 минут
   после старта; либо документированный вердикт с доказательствами.

## Стоп-условие

Три цикла исправлений без загрузки — зафиксировать вердикт, не тратить больше времени;
Фаза 4 продолжается на физическом устройстве.

## Результат

Промежуточно (12.12.2026):

- Kernel log (`-show-kernel`) без паники: init доходит до `adbd` за ~4 минуты,
  HAL-сервисы стартуют, ошибок VINTF/симлинков — обычный шум.
- `system_server` не появляется; `zygote64` в состоянии `D` (uninterruptible sleep),
  load average 6–10, `sys.boot_completed` пуст после 11 минут.
- Вывод: H3 (kernel panic) и H4 (битый userdata) не подтверждаются.
  Наиболее вероятны H1/H2: загрузка идёт, но в nested WHPX настолько медленная,
  что preload/dexopt zygote не завершается за десятки минут.
- На VM запущен фоновый ожидающий процесс (`tools/vm-wait-boot.ps1`, до 30 минут),
  результат пишется в `C:\Kiberkit\out\avd-boot-status.txt`.
- Следующий шаг: при `boot_completed=1` зафиксировать время холодной загрузки,
  сохранить snapshot и использовать quick-boot; при таймауте — вердикт
  «эмулятор API 36 в этой VM непригоден», перейти на облегчённый ATD-образ
  или физический телефон (Фаза 4).

Проверка ATD (12.12.2026):

- Установлен `system-images;android-35;aosp_atd;x86_64`, создан AVD `kk-atd`
  (4 vCPU, 3 ГБ), запуск `-no-window -gpu swiftshader_indirect -no-snapshot-load`.
- adb online примерно через 4 минуты, `init.svc.zygote=running`,
  `sys.boot_completed` пуст и на 7-й минуте, load average 7.79.
- Вывод: образ не был узким местом. Замедление даёт nested WHPX на AMD
  (гостевая нагрузка ~8 при 4 vCPU, хост отдаёт ~0.8 ядра qemu).
  Ни API 36 (google_apis), ни ATD API 35 не укладываются в приемлемое время.

Решение (12.12.2026): поднята отдельная Linux VM на Proxmox.

- VM 101 `kk-android`: Ubuntu 24.04, 4 vCPU, 8 ГБ, `192.168.1.110`, `/dev/kvm` доступен.
- `emulator -accel-check`: **KVM (version 12) installed and usable**.
- AVD `kk-atd`: `aosp_atd` API 35, 4 cores, 3 ГБ, запуск `-no-window -no-audio`.
- **Холодная загрузка: 30 секунд.** Загрузка из snapshot: **4 секунды**.
  adb видит `emulator-5554`, 168 пакетов, model `Android ATD built for x86_64`.
- Linux VM — основной Android-эмулятор. AVD в Windows VM остановлены,
  образы оставлены. Сборка APK остаётся на `server2025`, APK копируется
  в Linux VM (`scp`) и ставится через `adb install`.

Уточнение (13.12.2026): Proxmox-сессия закрепила `/opt/android-sdk` и
запуск из него; холодный boot по их замеру — **20 с**. Наш дубль SDK
в `~` удалён. ATD не рендерит экран: `screencap` чёрный даже на home,
поэтому ATD — только функциональные проверки (install, pid, logcat,
VpnService); для визуального UI нужен google_apis AVD или телефон.

Визуальная проверка (13.12.2026): на VM 101 создан AVD `kk-ui`
(`system-images;android-35;google_apis;x86_64`, 4 cores / 3 ГБ,
`-gpu swiftshader_indirect`). MAUI APK установлен и отрисовался:
«Hello, World!» / «Click me», скриншот снят через `adb exec-out screencap`.
Роли: `kk-atd` — быстрые функциональные прогоны, `kk-ui` — визуальные.



