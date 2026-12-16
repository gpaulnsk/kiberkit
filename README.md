# Kiberkit

Клиент и инфраструктура для собственного VPN-обхода блокировок: Windows-клиент,
Android-клиент, общая библиотека и серверный control plane на VPS.

Проект вырос из переносного комплекта «Киберкит» (PowerShell + AmneziaWG/mihomo).
Текущая ветка разработки — WPF/MAUI-клиенты на .NET 11 с одним неизменным сервером.

## Статус

- Версия: **0.1.1** (pre-release, идёт пилот).
- Windows: WPF-Киберкит (подключение, трей, enrollment, обновление) и WPF-админка
  (заявки, клиенты, сервер, отчёты).
- Android: MAUI-клиент на mihomo (gomobile AAR), VpnService, always-on,
  enrollment в приложении.
- Сервер: Python control plane (`server/`), API v2, AmneziaWG; код сервера
  в репозитории — для справки и разработки, боевой экземпляр живёт отдельно.

Релизы: <https://github.com/gpaulnsk/kiberkit/releases> — APK/AAB, Windows
setup/zip и ядра (`mihomo.aar`, `mihomo.exe`) с контрольными суммами.

## Структура

| Путь | Что это |
|---|---|
| `src/Kiberkit.Core` | общие модели, enrollment, профили, обновления |
| `src/Kiberkit.Core.Windows` | WinInet-прокси, автозапуск, процесс mihomo |
| `src/Kiberkit.Core.Android` | Android-специфичный код ядра |
| `src/Kiberkit.Windows.Wpf` | WPF-Киберкит |
| `src/Kiberkit.Admin.Wpf` | WPF-админка |
| `src/Kiberkit.Android.Maui` | Android-клиент (MAUI) |
| `tests/Kiberkit.Tests` | xUnit-тесты |
| `server/` | control plane: API v2, `kkctl.py`, профиль-шаблон |
| `android/` | обёртка mihomo (gomobile) и скрипты сборки AAR |
| `installer/` | Inno Setup скрипт Windows-установщика |
| `docs/` | планы, CI, подпись, пилот, интеграция Android |
| `tools/` | сборка VM, синхронизация, публикация релизов |

## Сборка

Требуется .NET 11 SDK (Windows для WPF, Linux/Windows для MAUI Android).

```powershell
dotnet test tests/Kiberkit.Tests/Kiberkit.Tests.csproj -c Release
dotnet publish src/Kiberkit.Windows.Wpf/Kiberkit.Windows.Wpf.csproj -c Release -r win-x64 --self-contained true -o out/Kiberkit
dotnet publish src/Kiberkit.Admin.Wpf/Kiberkit.Admin.Wpf.csproj -c Release -o out/admin
```

Android (нужен workload `maui-android`, JDK 21, Android SDK 36; ядро
`mihomo.aar` скачивается из Release `android-core-v1`):

```powershell
dotnet workload install maui-android
dotnet publish src/Kiberkit.Android.Maui/Kiberkit.Android.Maui.csproj -f net11.0-android -c Release -p:AndroidPackageFormats=apk
```

Windows-установщик: Inno Setup 6, `installer/Kiberkit.iss`.

CI: `.github/workflows/windows.yml` и `android.yml`; ядра не лежат в git,
а скачиваются из Release-ассетов и проверяются по SHA256.

## Безопасность

- В репозитории нет приватных ключей, токенов и клиентских профилей.
  Профили выдаются устройству через enrollment и хранятся только на нём.
- Секреты для сборки (keystore) передаются в CI через GitHub Secrets.
- Нашли уязвимость — не открывайте публичный issue с деталями; напишите
  владельцу репозитория.

## Лицензия

GPL-3.0 (`LICENSE`): клиенты распространяются вместе с ядром mihomo
(MetaCubeX, GPL-3.0). Тексты лицензий и source offer для ядра — в
соответствующих Release-ассетах.

Сторонние компоненты: mihomo (GPL-3.0), .NET/MAUI (MIT),
BouncyCastle (MIT), Inno Setup (лицензия Inno Setup).
