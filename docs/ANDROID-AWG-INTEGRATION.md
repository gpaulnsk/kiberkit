# Android: VpnService + AmneziaWG (статус и блокер)

Дата: 13.12.2026. Ветка `feat/wpf-maui`.

## Что сделано

- Go-обёртка `android/awg-mobile` (gomobile): `NewTunnel(fd, uapi)`,
  `Close()`, verbose-логи. Собирается в `awg.aar` (arm64 + x86_64)
  скриптом `build-aar.ps1`; NDK берётся через junction `C:\AndroidSdk`.
- C# `KkVpnService` (MAUI): foreground-сервис `specialUse`,
  `VpnService.Builder` (IPv4-only, DNS 1.1.1.1/8.8.8.8, MTU 1280),
  JNI-вызов `mobile.Mobile.newTunnel(long, String)`.
- `MainPage`: профиль и ключ из external files, кнопки connect/disconnect,
  автостарт по `--ez autostart true`, проба HTTPS.
- `WireGuardUapi` в Core: парсит WG-прокси из выданного профиля,
  строит UAPI (hex-ключи, endpoint, allowed IPs, AmneziaWG-опции).
- APK ставится на `kk-ui` (API 35), `tun0` создаётся, адрес 10.8.2.22/24,
  сервис foreground, ошибок VpnService нет.

## Блокер

Handshake не завершается. Проверено:

- `tcpdump` на VPS: пакеты клиента приходят, сервер отвечает
  (`In`/`Out` на 51821), но `awg show` для 10.8.2.22 не обновляет
  handshake; клиент повторяет initiation каждые 5 с.
- Версии клиента: v3.1.20261116, v3.0.3, 27e661d (апрель 2025).
  Легаси отвергает `s3` в UAPI; текущий UAPI отправляет только
  `jc/jmin/jmax/s1/s2`. Handshake всё равно не проходит.
- Сервер: `amneziawg_go 0.0.20250522`, `amneziawg_tools 3.1.20260812`
  (см. `shared/versions.json`) — вероятно, несовпадение протокола/
  header protection между серверным и клиентским amneziawg-go.
- Mihomo на Windows (`v1.19.34`) с этим же профилем работает,
  значит сервер и профиль корректны, проблема в нашем Go-ядре.

## Следующий шаг

Перейти на **mihomo/CMFA Android core** (libmihomo), который уже
поддерживает AmneziaWG, WARP и rule-providers и проверен на десктопе.
Варианты:

1. Взять `libmihomo` AAR из ClashMetaForAndroid и вызывать его
   `Mihomo.startTun(fd, config)` через JNI (аналогично текущей обёртке).
2. Собрать mihomo как gomobile AAR с обёрткой `StartTun(fd, yaml)`.
3. Как временный fallback — пересобрать серверный контейнер на той же
   версии amneziawg-go, что и клиент (требует изменения сервера,
   без разрешения не делать).

## Воспроизведение

```powershell
# AAR
git -C C:\Kiberkit\awg-go checkout <tag>
powershell -File C:\Kiberkit\android\awg-mobile\build-aar.ps1

# APK
powershell -File C:\Kiberkit\tools\vm-publish-apk.ps1

# Устройство (Linux VM 101)
adb install -r app.apk
adb push vpn-profile.yaml /sdcard/Android/data/org.kiberkit.client/files/
adb push wg-private.key   /sdcard/Android/data/org.kiberkit.client/files/
adb shell appops set org.kiberkit.client ACTIVATE_VPN allow
adb shell am start -n org.kiberkit.client/crc...MainActivity --ez autostart true
```
