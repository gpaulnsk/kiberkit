# Android VPN: VpnService + mihomo (рабочий срез)

Дата: 13.12.2026. Ветка `feat/wpf-maui`.

## Итог

Android-клиент поднимает VPN на **mihomo v1.19.34** (тот же движок, что
на Windows), с полным выданным профилем: правила, rule-providers,
AmneziaWG к VPS и WARP.

- `tun0` создаётся через VpnService, mihomo получает fd через
  `tun.file-descriptor` и сам читает пакеты (stack gvisor).
- Канал к VPS поднят: на сервере `awg show` для 10.8.2.22 обновляет
  handshake, растут rx/tx.
- WARP работает: `api.ipify.org` в Chrome отдаёт Cloudflare-адрес
  `104.28.245.70`.
- Правила применяются: в логе mihomo видно
  `deepl.com ... using ChatGPT-Швеция[Швеция_Амнезия]`.
- DeepL показывает «Unavailable in your region» — это блокировка
  датацентрового IP VPS, а не сбой маршрута.

## Архитектура

- `android/mihomo-mobile` — gomobile-обёртка:
  `StartTun(fd, yaml, homeDir)` → `constant.SetHomeDir`,
  `executor.ParseWithBytes`, `executor.ApplyConfig`; `Stop()`.
- AAR: `mihomo.aar` (arm64 + x86_64, ~92 МБ) собирается
  `build-aar.ps1`; в `Kiberkit.Android.Maui.csproj` подключён как
  `AndroidLibrary`.
- `KkVpnService` (C#): foreground `specialUse`, VpnService.Builder
  (IPv4, DNS 1.1.1.1/8.8.8.8, MTU из профиля), JNI-вызов
  `mobile.Mobile.startTun(long, String, String)`.
- Своё приложение исключено из VPN (`AddDisallowedApplication`), чтобы
  сокеты mihomo не уходили в собственный tun. Поэтому app-probe ходит
  напрямую и не является проверкой туннеля.
- Параметры последнего подключения (профиль, ключ, адрес, MTU) лежат в
  приватных `files/vpn`; при старте без extras (always-on, перезагрузка)
  сервис поднимается из них.
- Статус: сервис пишет `files/vpn/state.txt` (`starting` / `connected
  mihomo …` / `stopped`), UI его опрашивает. RESTful API на
  Android-сборке mihomo не поднимается, поэтому контроллер не используется.
- `MihomoAndroidConfig` в Core добавляет к профилю:
  `tun: enable, stack gvisor, file-descriptor, auto-route false,
  dns-hijack any:53`.

## Always-on и kill switch

- Манифест: `android.net.VpnService.SUPPORTS_ALWAYS_ON=true` в
  `<application>`, intent-filter `android.net.VpnService`, FGS
  `specialUse`; сервис `BIND_VPN_SERVICE`.
- Параметры последнего подключения сохраняются в `files/vpn`, поэтому
  при старте без extras сервис поднимается сам.
- Проверено на `kk-ui`: после `adb reboot` (unlock) VPN поднялся без
  запуска приложения — `tun0 10.8.2.21`, `VPN CONNECTED`,
  `always_on_vpn_lockdown=1` (block connections without VPN).
- UI Settings на эмуляторе показывает тумблеры выключенными/disabled
  (особенность страницы при legacy secure-настройке); фактическая
  проверка — состояние VPN после ребута. На реальном устройстве
  включать через Settings → VPN → KIBERKIT.
- Per-app routing: MVP исключает только собственное приложение
  (`AddDisallowedApplication`); выбор приложений — средствами ОС,
  отдельного UI нет.
- IPv6 в VPN выключен (`AllowFamily(AF_INET)`), сервер не форвардит
  IPv6; трафик IPv6 идёт вне туннеля.

## Патч mihomo

Стандартный mihomo на Android читает `/data/system/packages.xml`
(`buildAndroidRules`), что приложению недоступно. В `build-aar.ps1`
модуль копируется в `C:\Kiberkit\mihomo-src` и функция заменяется
заглушкой (per-app routing делает VpnService, нам он не нужен).

## Проверка

```powershell
powershell -File C:\Kiberkit\android\mihomo-mobile\build-aar.ps1
powershell -File C:\Kiberkit\tools\vm-publish-apk.ps1
```

```bash
adb install -r app.apk
adb push vpn-profile.yaml /sdcard/Android/data/org.kiberkit.client/files/
adb push wg-private.key   /sdcard/Android/data/org.kiberkit.client/files/
adb shell appops set org.kiberkit.client ACTIVATE_VPN allow
adb shell am start -n org.kiberkit.client/crc...MainActivity --ez autostart true
adb logcat -d | grep -E 'GoLog|KiberkitVpn'
```

Признаки успеха: `mihomo started, fd=...`, `tun0` с адресом профиля,
handshake на VPS, в логах mihomo строки `using ...`.

## Ограничения

- APK ~124 МБ из-за mihomo + gvisor.
- rule-providers кэшируются в `files/mihomo`; первый запуск дольше.
- DeepL/некоторые сервисы блокируют IP VPS — это политика сервиса.
- WARP-маршрут зависит от сети; при недоступности MASQUE остаются
  правила DIRECT/VPS.
- Старая обёртка `android/awg-mobile` (amneziawg-go) не используется:
  handshake с сервером не завершался.

## Восстановление после сна и смены сети (0.7.7)

Симптом: после долгого простоя (экран выключен, Doze, смена Wi-Fi/LTE)
трафик через VPS и Telegram переставал идти до ручного переподключения.

Причины и исправления:

- **Keep-alive.** В профилях WireGuard не было `persistent-keepalive`, и
  NAT-мэппинг оператора замолкал без пакетов. `MihomoAndroidConfig`
  добавляет `persistent-keepalive: 25` каждому `type: wireguard`
  (явно заданное значение не переопределяется); шаблоны сервера тоже
  дополнены этой строкой.
- **Rebind WireGuard (mihomo#3522).** `sing-wireguard` держит connected
  UDP-сокет и не пересоздаёт его при смене интерфейса. В AAR
  (`android-core-v2`) добавлен патч `WireGuard.Rebind()`
  (`BindUpdate` + keepalive) и `mobile.Rebind()`; при смене сети сервис
  вызывает `rebind` через JNI до перезапуска ядра.
- **Свои outbound'ы освобождаются.** `Stop()`/`StartTun()` закрывают
  прежние WireGuard/MASQUE-адаптеры (mihomo#3468), чтобы старый
  WireGuard с тем же ключом не перехватывал handshake.
- **Слежение за физической сетью.** `KkVpnService` регистрирует
  `NetworkRequest` с `INTERNET` + `NOT_VPN` (default callback у
  VPN-приложения отдаёт сам VPN): новый физический интерфейс или потеря
  одного из нескольких запускает debounce-recovery.
- **Проверка после пробуждения/смены сети.** Экран (`ACTION_SCREEN_ON`,
  `ACTION_USER_PRESENT`) или сеть → `Rebind`, затем health-check через
  локальный mixed-port `127.0.0.1:7890` на `https://speedtest.net/`
  (правило `ChatGPT-Швеция`); при неудаче — полный перезапуск ядра
  (`Establish` нового TUN fd + `startTun`), с повторами при ошибке и
  ограничением частоты (20 с). После авто-перезапуска выполняется
  отложенная проверка `verify` с повторным rebind при необходимости.
- Состояние `reconnecting` показывается в UI как «Подключение...».

Проверено на эмуляторе (VM 101, Android 15, `mihomo-mobile/3`):
- старт: `connected mihomo mihomo-mobile/3`, `play.google.com` 302 за
  0.37 с;
- блокировка экрана/пробуждение: `tunnel check ok (wake)`, без
  переподключения;
- Wi-Fi off/on: `physical network available` → `wireguard rebind
  requested` → `tunnel check ok (network)`, `play.google.com` 302 за
  0.33 с без перезапуска ядра;
- мёртвый туннель (health-check блокирован) + пробуждение: `tunnel
  unhealthy after wake, restarting` → `mihomo started (recovered after 1
  attempt(s))`.
