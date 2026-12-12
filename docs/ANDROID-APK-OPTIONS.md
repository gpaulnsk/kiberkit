# Киберкит на Android (APK) — варианты и анализ

Дата: 12.12.2026. Это дополнение к `docs/EXE-OPTIONS.md`.
Android — **отдельная платформа**, а не альтернатива Windows-EXE.
Windows-админка и сервер остаются; Android-клиент — новый продукт.
Единый проект Windows + Android + сервер: `docs/MULTIPLATFORM-PROJECT.md`.

## 1. Что можно переиспользовать

- серверный control plane и API v2 (заявки, enrollment, профиль,
  отчёты);
- схему профиля v2 и правила маршрутизации;
- Go-keygen (или его логику);
- `mihomo`/AmneziaWG как ядро (но не `mihomo.exe` — на Android нужен
  мобильный бинарник/библиотека);
- дизайн-токены `DESIGN.md` (адаптировать под Material 3).

Нельзя переиспользовать:

- PowerShell/WinForms UI;
- Windows-специфичные P/Invoke (WinINet, реестр, процессы `.exe`);
- `mihomo.exe` и Windows-пути;
- автозапуск через HKCU и системный прокси Windows.

## 2. Ключевое ограничение: VPN на Android

Любой VPN-клиент обязан использовать **`VpnService`**:

- пользователь явно разрешает VPN;
- нужен foreground service с уведомлением;
- Android 13+ — разрешение на уведомления;
- Android 14+ — тип foreground service;
- always-on VPN, per-app routing, DNS, IPv6, kill switch — отдельная
  работа;
- без root; root-режим не обязателен.

Ядро должно уметь работать с TUN-файлом от `VpnService`:

- **AmneziaWG** — есть открытый Android-клиент
  `amnezia-vpn/amneziawg-android` (Kotlin/Java) и `wgtunnel/android`
  (WireGuard + AmneziaWG);
- **mihomo/Clash.Meta** — `MetaCubeX/ClashMetaForAndroid` (CMFA) —
  зрелый клиент с `VpnService`, правилами и mihomo; лицензия GPL-3.0;
- `mihomo` можно собрать как Android-библиотеку (gomobile/JNI), но
  это отдельная сборка, не Windows exe.

Проверить до выбора:

- поддерживает ли Android-сборка mihomo `amnezia-wg-option`
  (obfuscation) из вашего профиля;
- поддерживает ли она WARP MASQUE и rule-providers;
- если нет — брать AmneziaWG Android как ядро, а правила реализовывать
  отдельно.

## 2a. Проверка mihomo/CMFA для полного профиля (12.12.2026)

Проверены исходники **ClashMetaForAndroid (CMFA) v2.11.37**:

- релиз 11.11.2026, APK arm64 ~47.7 МБ, universal ~122.9 МБ;
- `targetSdk = 35`, `minSdk = 21`; для Google Play с 31.08.2026 нужен
  **targetSdk 36**, значит форк CMFA придётся обновлять;
- ядро — mihomo, подключаемое как Go-исходники; в `go.mod` есть
  `github.com/metacubex/amneziawg-go` (версия 2026-09-08), gvisor,
  sing-wireguard и сам mihomo (module + replace на vendored source);
- значит **AmneziaWG-опции, WireGuard, rule-providers и MASQUE** на
  уровне ядра присутствуют; полный профиль должен парситься;
- CMFA — GPL-3.0; форк/распространение обязывает соблюдать GPL.

Но это **не доказывает E2E на устройстве**. Обязательно проверить:

- [ ] импорт санитизированного полного профиля в CMFA;
- [ ] в логах нет ошибок `amnezia-wg-option`;
- [ ] MASQUE-прокси поднимаются;
- [ ] rule-providers скачиваются и правила применяются;
- [ ] VpnService работает при блокировке экрана/перезагрузке.

Если CMFA не тянет полный профиль, остаётся простой
`android-amneziawg-simple`: AmneziaWG Android/wgtunnel понимает
WireGuard/AmneziaWG, но не mihomo-правила/MASQUE.

## 3. Варианты Android-клиента

### A. Нативный Kotlin + Jetpack Compose (рекомендуемый)

**Что установить:**

- **Android Studio** (актуальная версия);
- Android SDK: **compileSdk/targetSdk 36** (Android 16) — требование
  Google Play для новых apps/обновлений с 31.08.2026;
- JDK (в составе Android Studio), Kotlin, Gradle;
- Android NDK + CMake, если собирать Go/C-ядро;
- Go + `gomobile` (`golang.org/x/mobile/cmd/gomobile`), если
  интегрировать mihomo/AmneziaWG как AAR;
- устройство/эмулятор, `adb`;
- release keystore для подписи APK/AAB.

**Как реализовать:**

- Kotlin + Compose, Material 3; тема из `DESIGN.md`;
- `VpnService` + foreground service + уведомление;
- ядро: AmneziaWG Android/wgtunnel или mihomo AAR; TUN fd;
- enrollment: HTTPS/JSON к вашему control API, ключи в Android Keystore;
- профиль: импорт/установка, проверка, запуск/остановка;
- always-on/per-app/DNS/IPv6/kill switch — по объёму;
- диагностика: HTTP через VPN и напрямую, отправка отчёта;
- подпись APK/AAB, версионирование.

**Плюсы:** лучший контроль, нативный VPN, Material 3, Play/F-Droid,
нормальная интеграция с Android.  
**Минусы:** отдельный продукт, Kotlin/Android NDK, много работы;
Play-политика и target API.

### B. Форк AmneziaWG for Android / wgtunnel

**Что установить:** Android Studio, Android SDK, JDK, Kotlin/Gradle;
NDK — по необходимости.

**Как реализовать:**

- взять `amnezia-vpn/amneziawg-android` или `wgtunnel/android` как базу;
- добавить enrollment/control API, профиль Киберкит, брендинг, экраны;
- проверить лицензию (GPL-3.0 и совместимость с проектом);
- собрать APK/AAB, подписать.

**Плюсы:** быстрее всего получить рабочий AmneziaWG-VPN; готовый
VpnService/ядро/импорт конфигов.  
**Минусы:** чужой UX/кодовая база, GPL-обязательства, интеграция
control plane, обновления upstream, риск конфликта брендов.

### C. Форк ClashMetaForAndroid (CMFA)

**Что установить:** Android Studio, SDK 36, JDK, Gradle, NDK (если
собирать mihomo), Go.

**Как реализовать:**

- CMFA уже даёт mihomo + VpnService + правила + профили;
- добавить enrollment, профиль v2, WARP/AmneziaWG (если core
  поддерживает), брендинг;
- проверить GPL-3.0 и совместимость;
- собрать APK/AAB.

**Плюсы:** ближе всего к текущему full-profile (VPS/WARP/AI/RU), зрелый
mihomo-клиент, правила и rule-providers.  
**Минусы:** тяжёлый upstream, GPL, AmneziaWG-поддержку надо проверить;
интеграция control plane и UX; Play-политика.

### D. Flutter / React Native + нативный VPN-плагин

**Что установить:** Flutter SDK или Node/React Native + Android Studio,
SDK 36, JDK; нативный Kotlin-плагин для VpnService/ядра.

**Как реализовать:** UI на Dart/JS, VPN и ядро — Kotlin/JNI.

**Плюсы:** быстрый UI, кросс-платформенность (если позже iOS).  
**Минусы:** два стека, плагин всё равно нативный, VPN-логику не
упрощает; для одного Android-клиента избыточно.

### E. .NET MAUI

**Что установить:** VS 2026 + workload .NET MAUI, Android SDK/JDK,
NDK.

**Как реализовать:** C# UI, Android-биндинги VpnService/JNI, ядро
AmneziaWG/mihomo.

**Плюсы:** C#, можно частично переиспользовать модели/JSON.  
**Минусы:** Windows-ядро (`P/Invoke`, реестр, процессы) не портируется;
VPN/JNI всё равно нативный; MAUI для VPN-трея не лучший выбор.
Не рекомендую.

### F. Go + gomobile/Fyne

**Что установить:** Go, gomobile, Android SDK/NDK.

**Плюсы:** Go-ядро/keygen рядом.  
**Минусы:** Fyne на Android экспериментальный, VPN UI/foreground
service всё равно нативный; не рекомендую.

## 4. Сравнение

| Критерий | WPF (Windows) | Android Kotlin | Форк AmneziaWG | Форк CMFA |
|---|---|---|---|---|
| Платформа | Windows 10/11 | Android | Android | Android |
| UI | XAML/C# | Compose/Kotlin | Kotlin/Java | Kotlin |
| VPN | mihomo.exe | VpnService + ядро | AmneziaWG | mihomo |
| Админка | DataGrid | нет (только клиент) | нет | нет |
| Формат | EXE | APK/AAB | APK/AAB | APK/AAB |
| Установка | VS 2026 + .NET 10 | Android Studio + SDK 36 + NDK | Android Studio | Android Studio + NDK |
| Подпись | SignPath/exe | keystore/Play | keystore | keystore |
| GitHub | просто | APK в Releases | APK | APK |
| Play | нет | target 36 + VpnService declaration | target 36 | target 36 |
| Трудозатраты | средние | высокие | средние | средние/высокие |
| Главный риск | C#-переезд | объём Android | GPL/чужой UX | GPL/AmneziaWG |

## 5. Google Play, GitHub, F-Droid

- **Google Play:** с 31.08.2026 новые apps и обновления должны
  target **API 36 (Android 16)**; для `VpnService` нужна декларация в
  Play Console; VPN-политика запрещает ad fraud и требует прозрачности.
  Play может ограничивать VPN/обходные приложения по региону/политике.
- **GitHub Releases:** APK можно выкладывать свободно; пользователь
  разрешает установку из неизвестных источников. Подпись — ваш keystore.
- **F-Droid:** хороший вариант для GPL/OSS; требует reproducible builds,
  FOSS-лицензию, отсутствие проприетарных блобов; APK подписывает
  F-Droid.
- **SignPath** для APK не применяется: Android подписывается APK
  Signature Scheme v2/v3 и keystore/Play App Signing.

## 6. Что установить — итог

Для нативного Android:

1. **Android Studio** (последняя).
2. **Android SDK 36**, build-tools, platform-tools, эмулятор.
3. JDK (в составе Android Studio), Kotlin, Gradle.
4. **Android NDK + CMake** — если собирать Go/C-ядро.
5. **Go + gomobile** — если mihomo/AmneziaWG как AAR.
6. Release keystore; Play Console/F-Droid — по желанию.

Для форка AmneziaWG/CMFA достаточно Android Studio + SDK + JDK;
NDK — если пересобирать ядро.

## 7. Рекомендация

- **Android — отдельный клиент, не замена WPF.** Если нужен только
  Windows, Android не обязателен.
- Если Android нужен:
  1. **нативный Kotlin + Compose + AmneziaWG/mihomo** — лучший
     долгосрочный вариант;
  2. **форк AmneziaWG Android** — быстрее получить рабочий туннель;
  3. **форк CMFA** — если важны rule-based профили и mihomo, но
     проверить AmneziaWG;
  4. Flutter/React Native — только если планируется iOS;
  5. MAUI/Go Fyne — не рекомендую.
- Для free GitHub: APK в Releases + keystore; Play — только если готовы
  к target 36, VpnService declaration и политике; иначе F-Droid/GitHub.
- Лицензии: AmneziaWG Android и CMFA — GPL; форк обязывает соблюдать
  GPL. Это совместимо с GPL-3.0-проектом, но не с MIT-only.

## 8. Что проверить перед стартом

- [ ] Нужен ли Android вообще (Windows-клиент уже работает).
- [ ] AmneziaWG или mihomo как ядро; поддерживает ли Android-сборка
      `amnezia-wg-option`.
- [ ] Нужны ли rule-based профили/WARP MASQUE на Android.
- [ ] Play или GitHub/F-Droid.
- [ ] Готовы ли к GPL-обязательствам форка.
- [ ] Есть ли Android-разработчик/время на NDK и VpnService.
- [ ] Какой minSdk (разумно 26–28) и targetSdk 36.
