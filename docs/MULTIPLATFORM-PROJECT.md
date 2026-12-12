# Один проект: сервер + Windows + Android

Дата: 12.12.2026. Дополнение к `docs/EXE-OPTIONS.md` и
`docs/ANDROID-APK-OPTIONS.md`.

Цель: один сервер, к которому подключаются клиенты Windows и Android;
один GitHub-репозиторий; админка остаётся Windows-приложением.

## 1. «Один проект» — это monorepo, а не одна UI-кодовая база

WPF работает только на Windows, Android требует Kotlin/Java и
`VpnService`. Поэтому «всё в одном проекте» означает **один репозиторий
и общий сервер/контракты**, а не один и тот же UI на обеих платформах.

Рекомендуемая структура:

```
kiberkit/
  server/                 # Python control plane, Caddy, systemd
  clients/
    windows/              # WPF .NET 10 + Kiberkit.Core
    android/              # Kotlin + Compose + VpnService
  shared/                 # OpenAPI, JSON Schema, profile v2, rules, fixtures
  tools/                  # сборка, релизы, проверки
  docs/
  .github/workflows/
```

Один GitHub-репозиторий, отдельные сборки под Windows/Android/Linux.

## 2. Рекомендуемый набор инструментов

### Сервер

- Python 3 stdlib — control plane (`kk_control.py`, `kkctl.py`);
- Caddy + systemd;
- AmneziaWG-контейнер как data plane;
- OpenAPI/JSON Schema для контрактов;
- GitHub Actions: Python-тесты, shellcheck, деплой-проверки.

Сервер не переписываем на C#/Kotlin: он уже работает и обслуживает
любой клиент по HTTP/JSON.

### Windows-клиент

- **VS 2026 Community** + workload **«.NET desktop development»**;
- **.NET 10 SDK**;
- **WPF** (выбран ранее) или WinForms;
- `Kiberkit.Core` — общая C#-логика: настройки, профили, процесс
  mihomo, WinINet, автозапуск, обновление, enrollment, диагностика;
- NuGet: `YamlDotNet`, `SSH.NET`, `xUnit`; трей — WinForms `NotifyIcon`
  или `Hardcodet.NotifyIcon.Wpf`;
- `mihomo.exe` остаётся внешним Go-бинарником.

### Android-клиент

- **Android Studio**, **Android SDK 36**, JDK, Kotlin, Gradle;
- **Jetpack Compose + Material 3**;
- `VpnService` + foreground service;
- ядро: AmneziaWG Android/wgtunnel или mihomo/CMFA;
- **NDK + CMake**, **Go + gomobile** — если собирать mihomo/AmneziaWG
  как AAR;
- release keystore; Play Console/F-Droid — по желанию.

### Общее

- `shared/openapi.yaml` — API v2;
- `shared/profile-v2.schema.json`, `features.schema.json`;
- `shared/rules/` — общие правила;
- `shared/fixtures/` — тестовые профили без ключей;
- генерация клиентов API: NSwag/C# и Ktorfit/OpenAPI Generator для
  Kotlin (опционально).

### CI и релизы

- GitHub Actions:
  - Windows: `dotnet restore/build/test/publish`;
  - Android: `gradlew assembleRelease/bundleRelease`, lint, unit-тесты;
  - сервер: Python-тесты, shellcheck;
  - shared: валидация OpenAPI/JSON Schema;
- GitHub Release: Windows zip, APK/AAB, server tar, `SHA256SUMS`;
- Windows exe — SignPath позже; Android APK/AAB — keystore/Play
  App Signing; SignPath для APK не применяется.

## 3. Совместимость профилей — главный технический вопрос

Сервер один, но ядра на клиентах могут быть разными:

- Windows: mihomo + AmneziaWG-опции, WARP MASQUE, rule-providers;
- Android: AmneziaWG Android (простой профиль) или CMFA/mihomo
  (правила, если поддерживает AmneziaWG).

Поэтому в enrollment нужно добавить **platform/capabilities**:

```json
{
  "name": "client7",
  "platform": "android",
  "core": "amneziawg",
  "capabilities": ["wireguard", "amneziawg"]
}
```

Сервер выбирает шаблон:

- `windows-mihomo-full` — VPS + WARP + правила;
- `android-mihomo-full` — если Android-сборка mihomo поддерживает
  `amnezia-wg-option`, WARP MASQUE и rule-providers;
- `android-amneziawg-simple` — только AmneziaWG-туннель без
  mihomo-правил/WARP (если Android-клиент на AmneziaWG).

Проверить до реализации:

- [ ] Android-сборка mihomo поддерживает `amnezia-wg-option`;
- [ ] поддерживает WARP MASQUE;
- [ ] поддерживает rule-providers и ваш профиль;
- [ ] если нет — Android получает отдельный простой профиль, а правила
      остаются на Windows.

Это позволяет «подключаться любым клиентом» к одному серверу, даже если
набор правил на Android будет проще.

## 4. Альтернативы «одна кодовая база»

### A. Kotlin Multiplatform + Compose Multiplatform

- Один Kotlin-код и UI для Android и Windows Desktop.
- Android: Compose + VpnService; Windows: Compose Desktop + JNA/Win32
  для трея/прокси; Go-ядро через JNI/exe.
- Установить: Android Studio/IntelliJ + Kotlin Multiplatform plugin,
  JDK, Android SDK 36, Compose Multiplatform, NDK, Go/gomobile.
- Плюсы: один язык, общий UI/модели, APK + Windows MSI/exe.
- Минусы: Windows-трей/прокси/админ-таблицы всё равно через JNA/Win32;
  Compose Desktop-экосистема меньше, чем WPF; VPN-часть платформенная.

### B. Flutter

- Один Dart-UI для Windows и Android; VPN — нативные плагины
  (Kotlin/Go/C++).
- Установить: Flutter SDK, Android Studio, Visual Studio с workload
  **Desktop development with C++** (для Windows), Android SDK 36,
  NDK.
- Плюсы: быстрый общий UI, APK + Windows exe.
- Минусы: VPN/трей/системный прокси/админ-таблицы — плагины; два-три
  языка; Windows-десктоп менее нативный.

### C. .NET MAUI / Avalonia

- Один C#/XAML: MAUI (Windows/Android) или Avalonia (Windows/Android).
- Установить: VS 2026 + .NET MAUI workload или Avalonia Templates;
  Android SDK 36, JDK, NDK.
- Плюсы: C#, общий `Kiberkit.Core` (частично), APK + Windows exe.
- Минусы: Android `VpnService`/JNI всё равно нативный; MAUI Windows —
  WinUI 3, трей/DataGrid сложнее; Avalonia Android менее проверена для
  VPN; не рекомендую как первый вариант.

### D. Go + Fyne/Wails

- Один Go-код; Fyne — Windows/Android, Wails — Windows (Android-поддержка
  не для VPN-трея).
- Плюсы: Go-ядро/keygen рядом.
- Минусы: Android VPN/foreground service, трей, админ-таблицы; Fyne
  Android экспериментальный; не рекомендую.

### E. WPF + MAUI (C#-вариант)

Один solution, один язык C#, но **две UI-реализации**:

- `Kiberkit.Core` — `net10.0`: модели, JSON, HTTP/enrollment, профиль,
  диагностика (без Windows/Android API);
- `Kiberkit.Core.Windows` — `net10.0-windows`: WinINet, реестр, процессы,
  mihomo.exe;
- `Kiberkit.Core.Android` — `net10.0-android`: VpnService, foreground
  service, Android Keystore, JNI/gomobile к mihomo/AmneziaWG;
- `Kiberkit.Windows.Wpf` — WPF UI и админка;
- `Kiberkit.Android.Maui` — MAUI UI для Android.

Установить:

- VS 2026 Community + workload **«.NET desktop development»** и
  **«.NET MAUI»**;
- .NET 10 SDK, Android SDK 36, JDK, Android NDK/CMake;
- Go + gomobile для Android-ядра; keystore.

Подробный чек-лист установки: `docs/SETUP-WPF-MAUI.md`.

Как реализовать:

- WPF — как в разделе WPF;
- MAUI Android: страницы XAML, `VpnService` через Android-биндинги
  (C#/Kotlin), TUN fd, foreground notification, JNI к Go-ядру;
- общий Core — только платформенно-нейтральные модели/HTTP/JSON;
- APK/AAB: `dotnet publish -f net10.0-android -c Release`, keystore,
  targetSdk 36;
- один GitHub repo, две CI-джобы: `dotnet build` Windows и Android.

Плюсы:

- один язык C# и один solution;
- общий Core/API/модели;
- WPF-админка остаётся;
- Android UI на C#/XAML, без Kotlin/Dart.

Минусы:

- WPF XAML и MAUI XAML **не разделяются** — две UI-кодовые базы;
- Android `VpnService`, foreground service и JNI всё равно нативные;
- MAUI Android менее предсказуем для VPN/фона, чем нативный Kotlin;
- MAUI Windows (WinUI 3) не используется, если Windows на WPF;
- APK больше, targetSdk 36, Play-политика;
- Core приходится делить на Windows/Android-части.

**Вывод:** WPF + MAUI — жизнеспособный C#-only путь, если команда хочет
один язык и готова к двум UI и нативному Android VPN. Для качества
Android-клиента WPF + Kotlin/Compose или KMP/Compose всё равно сильнее.

### Сравнение

| Вариант | Языки | UI Windows | UI Android | VPN | Трудозатраты |
|---|---|---|---|---|---|
| **Monorepo native** | C# + Kotlin + Python | WPF | Compose | нативный | высокие |
| **WPF + MAUI** | C# + Python | WPF | MAUI | нативный/JNI | высокие |
| KMP/Compose | Kotlin + Python | Compose Desktop | Compose | нативный | высокие |
| Flutter | Dart + Kotlin/C++ + Python | Flutter | Flutter | плагины | средне/высокие |
| MAUI/Avalonia | C# + Python | MAUI/Avalonia | MAUI/Avalonia | нативный/JNI | высокие |
| Go Fyne | Go + Python | Fyne | Fyne | ограниченный | высокие |

## 5. Что выбрать

**Рекомендация по умолчанию — monorepo native:**

- сервер Python (уже есть);
- Windows — WPF .NET 10 + `Kiberkit.Core`;
- Android — Kotlin + Compose + VpnService;
- общий OpenAPI/JSON Schema/профиль;
- один GitHub-репозиторий, отдельные CI-джобы.

Это сохраняет уже выбранный WPF и даёт лучший нативный VPN на Android.
Минус — два UI-стека, но каждый делает то, что умеет лучше всего.

**Если один язык/UI обязателен — Kotlin Multiplatform + Compose
Multiplatform.** Это ближе всего к «одной кодовой базе» для Windows и
Android. Flutter — второй вариант, если важнее скорость UI, а не
нативность.

**WPF + MAUI** — разумный C#-only компромисс, если команда не хочет
Kotlin: общий Core, WPF-админка, Android на MAUI. Но UI всё равно два,
а Android VPN/JNI нативный; для качества Android нативный Kotlin
лучше.

**Не рекомендую** .NET MAUI/Avalonia и Go Fyne/Wails как первый путь:
VPN/трей/админка всё равно потребуют платформенного кода, а риск
выше.

## 6. GitHub

- один public repo: `server/`, `clients/windows/`, `clients/android/`,
  `shared/`, `docs/`, `.github/workflows/`;
- лицензия проекта — GPL-3.0 (из-за mihomo/AmneziaWG/CMFA) или
  совместимая; `NOTICE`/`SOURCE-OFFER`;
- Windows: `dotnet publish` → zip/exe; SignPath позже;
- Android: `gradlew assembleRelease` → APK, `bundleRelease` → AAB;
  keystore в GitHub Secrets; Play/F-Droid опционально;
- GitHub Release: Windows zip, APK/AAB, server tar, `SHA256SUMS`;
- без секретов, ключей, профилей клиентов и `mihomo.exe` в git;
- CI: отдельные jobs, matrix; кэш NuGet/Gradle/Go;
- артефакты и SBOM; Dependabot.

## 7. Что установить — сводка

Для рекомендуемого monorepo:

1. **VS 2026 Community** + .NET desktop workload + .NET 10;
2. **Android Studio** + Android SDK 36 + JDK + Kotlin/Gradle;
3. **Android NDK + CMake** — для Go/C-ядра;
4. **Go 1.27.5** (уже есть) + gomobile;
5. Git, Python 3 (сервер), Docker/Caddy на VPS;
6. Inno Setup (Windows), keystore (Android);
7. GitHub CLI/аккаунт для релизов.

Для **WPF + MAUI** вместо Android Studio можно остаться в VS 2026:
добавить workload **.NET MAUI**, Android SDK 36 и JDK; NDK/CMake/Go —
для ядра. Но Android-UI и VPN всё равно потребуют Android-отладки.

Для KMP/Compose вместо VS 2026: Android Studio/IntelliJ + Kotlin
Multiplatform plugin + Compose Desktop; .NET не нужен.

## 8. Порядок работ

1. Зафиксировать OpenAPI v2, profile v2, platform/capabilities.
2. Windows: WPF + Core (MVP: подключение, профиль, прокси, enrollment).
3. Android: MVP на AmneziaWG или CMFA; enrollment и простой профиль.
4. Сервер: выбор шаблона профиля по platform; админка показывает
   платформу.
5. Общие тесты: один сервер, два клиента, один peer-слот.
6. CI/релизы: Windows zip, APK/AAB, server tar, SHA256.
7. Подпись: SignPath для Windows, keystore/Play для Android.
8. Публикация на GitHub по `docs/GITHUB-PUBLISHING.md`.

## 9. Итог

- «Один проект» = **один GitHub-репозиторий и один сервер**, а не один
  UI-код.
- Лучший баланс: **Python server + WPF Windows + Kotlin Compose
  Android + shared contracts**.
- Если нужна одна кодовая база: **Kotlin Multiplatform + Compose
  Multiplatform**.
- **WPF + MAUI** — C#-only компромисс: общий Core и один solution, но
  две UI-реализации и нативный Android VPN/JNI; для качества Android
  Kotlin/Compose лучше.
- Профили должны учитывать платформу: Windows — full mihomo; Android —
  mihomo/CMFA, если тянет AmneziaWG + MASQUE + rule-providers, иначе
  простой AmneziaWG-профиль.
- CMFA v2.11.37 содержит amneziawg-go и mihomo, но требует E2E-теста
  полного профиля на устройстве и обновления targetSdk до 36 для Play.
