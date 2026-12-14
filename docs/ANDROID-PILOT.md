# Пилот Android на физическом телефоне

Дата: 13.12.2026. Статус: **подготовлено, ждёт телефон** (нужен человек).

Цель: проверить release APK `v0.1.0` (package `org.kiberkit.client`,
подпись `CN=Kiberkit`) на реальном устройстве: VPN, маршруты, always-on,
kill switch, перезагрузка, расход батареи.

## Предусловия

- Android 10+ (targetSdk 36), Wi-Fi в той же сети, что VM 101
  (`192.168.1.110`), либо USB-доступ к машине.
- На телефоне: «Для разработчиков» → «Отладка по Wi-Fi» включена.
- APK: `C:\Users\Paul\.kiberkit\release2\kiberkit-android.apk`
  (sha256 сверять с `SHA256SUMS` релиза `v0.1.0`).
- Тестовый клиент: слот 21 (`kk-android2`, control
  `client_7e5874d499003495`); при необходимости новый approve.

## Шаг 1. Подключение (человек + агент)

На телефоне: «Отладка по Wi-Fi» → «Подключить устройство с помощью кода
сопряжения». Записать: IP телефона, порт сопряжения, 6-значный код.

На VM 101:

```bash
export PATH=$PATH:/opt/android-sdk/platform-tools
adb pair <IP>:<PAIR_PORT> <CODE>
adb connect <IP>:<DEBUG_PORT>     # порт с основного экрана отладки
adb devices
```

Ожидается: `device` (не `unauthorized`/`offline`).

## Шаг 2. Установка APK

С хоста на VM 101 (124 МБ, ~8 с):

```powershell
scp -i C:\Users\Paul\.ssh\kk_linux_ed25519 `
  C:\Users\Paul\.kiberkit\release2\kiberkit-android.apk `
  ubuntu@192.168.1.110:/tmp/kiberkit-android.apk
```

На VM 101:

```bash
adb install -r /tmp/kiberkit-android.apk
adb shell monkey -p org.kiberkit.client -c android.intent.category.LAUNCHER 1
```

Если стояла debug-сборка с другой подписью — сначала
`adb uninstall org.kiberkit.client` (данные потеряются).

## Шаг 3. Enrollment и VPN

1. В приложении: «Регистрация» → заявка (сервер по умолчанию
   `https://kiberkit.duckdns.org/`).
2. На VPS: `python3 /opt/kiberkit-control/kkctl.py requests` → взять
   `req_...` → `approve <req_id> 21`.
3. В приложении дождаться профиля, нажать «Подключить», разрешить VPN
   (системный диалог), проверить статус и трафик.

Проверка маршрутов в браузере телефона: chatgpt.com, gemini.google.com,
youtube.com, vk.ru; приложение не должно падать при переключении
Wi-Fi/LTE.

## Шаг 4. Always-on и kill switch

Настройки Android → VPN → «Киберкит»: «Постоянная VPN» (always-on) —
по желанию; «Блокировать соединения без VPN» (lockdown) — **выключить**,
если используется раздельное туннелирование (галочки в «Приложениях»).

Почему: с lockdown Android блокирует весь трафик вне туннеля — приложения
без галочки остаются без интернета, и при выключенном ките интернета нет
тоже. Это поведение системы, приложение его не обходит. Если включена и
«Постоянная VPN», выключить кит из приложения не получится: система
поднимает туннель заново.

Проверка: при выключенном ките интернет у всех приложений; при включённом
через VPS идут только отмеченные, остальные — напрямую.

## Шаг 5. Доказательства

- `adb logcat -d | Select-String 'org.kiberkit|KkVpnService|FATAL'`
  (на VM 101: `adb logcat -d | grep -E 'org.kiberkit|KkVpnService|FATAL'`).
- Сервер: `ssh root@46.226.165.226 "docker exec amnezia-wg awg show wg0"` —
  handshake и растущий transfer у пира слота 21.
- Скриншоты: главный экран приложения, системный экран VPN.
- Батарея: `adb shell dumpsys batterystats --charged org.kiberkit.client`
  или настройки телефона через 30–60 мин.

## Откат

```bash
adb uninstall org.kiberkit.client
ssh root@46.226.165.226 "python3 /opt/kiberkit-control/kkctl.py revoke client_7e5874d499003495"
```

## Результаты пилота 13.12.2026 (Redmi Note 8 Pro)

- Enrollment: заявка `redminote8pro` → approve, слот **23** (`10.8.2.23`),
  клиент `client_3de6c7bec9ba09ba`.
- VPN работает: сервер видел handshake и рост трафика
  (`3.09 MiB` принято / `12.25 MiB` отправлено), приложения ChatGPT/Gemini
  открывались.
- Always-on: после перезагрузки VPN поднимается сам, интернет работает
  без ручного включения.
- Найден и исправлен дефект: UI показывал «не подключено» после
  перезагрузки (состояние читалось только по кнопке). В 0.1.1 состояние
  опрашивается каждые 2 с и при появлении страницы — проверено, после
  перезагрузки показывает «VPN подключён».
- Иконка: вместо дефолтной MAUI поставлен фирменный кит
  `assets/kit-logo.png` (adaptive icon + splash); версия видна в UI
  (`v0.1.1`).
- Kill switch: MIUI 12 связывает «Блокировать соединения без VPN» с
  «Постоянной VPN» — отдельно не включается. Это системное поведение,
  отдельный тест на этой прошивке не применим; оба тумблера включаются
  вместе. ⚠ С раздельным туннелированием (per-app allowlist) lockdown
  несовместим: приложения вне списка лишаются интернета, а при
  выключенном ките трафик блокируется целиком. На телефоне владельца
  14.12.2026 lockdown выключен, прямой интернет заработал.
- Ограничения среды: MIUI запрещает `adb shell input` без
  «Отладки по USB (Настройки безопасности)», а установку APK через adb —
  без Mi-аккаунта (`INSTALL_FAILED_USER_RESTRICTED`). APK ставится
  вручную из «Загрузок»; беспроводная отладка периодически отваливается.


- Release APK не debuggable: `run-as`/`files/` недоступны, состояние — по UI,
  logcat и серверу.
- Установщик/APK не подписаны сертификатом Microsoft/Play; для пилота это ок.
- При смене keystore старую версию нужно удалять (подпись не совпадёт).
