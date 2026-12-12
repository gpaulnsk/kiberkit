# Установка для WPF + MAUI (Windows + Android)

Дата: 12.12.2026. Это установочный чек-лист под попытку WPF + MAUI.
Код пока не начинаем: сначала ставим инструменты и проверяем сборку
пустых проектов.

## 1. Что должно быть на машине

- Windows 10/11 x64 (лучше Windows 11);
- 16 ГБ RAM минимум, 32 ГБ желательно;
- 30–50 ГБ свободного места (VS + Android SDK + эмулятор);
- включённая виртуализация (Hyper-V/WHPX) — если нужен эмулятор;
- Git;
- Go 1.27.5 уже есть в `C:\Tools\Go`;
- аккаунт GitHub — позже.

Сейчас на машине **нет** `dotnet` и Visual Studio. Их нужно поставить.

## 2. Visual Studio 2026 Community

Скачать Visual Studio 2026 Community и в установщике выбрать workloads:

- [ ] **.NET desktop development** — WPF, WinForms, .NET 10 SDK;
- [ ] **.NET Multi-platform App UI development** — MAUI, Android;
- [ ] **Windows 10/11 SDK** — в составе workload;
- [ ] **.NET 10 SDK** — в составе workload.

В Individual components проверить/добавить:

- [ ] Android SDK (API 36 / Android 16);
- [ ] Android SDK Build-Tools;
- [ ] Android Emulator;
- [ ] Android platform-tools (`adb`);
- [ ] Microsoft OpenJDK (JDK 17/21 — тот, что предлагает workload);
- [ ] Android NDK (side-by-side) — если будем собирать Go/C-ядро;
- [ ] CMake — для NDK/JNI;
- [ ] Git for Windows (если ещё нет).

Если Android SDK не ставится через VS — поставить **Android Studio**
(только для SDK Manager/AVD/logcat) или Android command-line tools.

## 3. Проверка .NET/MAUI

Открыть новый терминал PowerShell:

```powershell
dotnet --info
dotnet workload list
```

Ожидается .NET 10 SDK и workload `maui` / `maui-android`.
Если workload нет:

```powershell
dotnet workload install maui
# или только Android:
dotnet workload install maui-android
```

Если что-то сломалось:

```powershell
dotnet workload repair
```

Проверить шаблоны:

```powershell
dotnet new list | Select-String -Pattern 'wpf|maui'
```

## 4. Android SDK и эмулятор

Проверить переменные/пути:

```powershell
adb version
adb devices
```

Если `adb` не найден, добавить в PATH:

```text
%LOCALAPPDATA%\Android\Sdk\platform-tools
```

В Android SDK Manager установить:

- [ ] Platforms: Android 16 (API 36);
- [ ] Build-Tools 36.x;
- [ ] Platform-Tools;
- [ ] Emulator;
- [ ] System Image: Google APIs x86_64 API 36 (для эмулятора).

Создать AVD в Android Studio/Device Manager. Если эмулятор не нужен —
подключить физический Android-телефон по USB с включённой отладкой.

## 5. Go + gomobile (для VPN-ядра)

Go уже есть. Проверить:

```powershell
go version
```

Поставить gomobile:

```powershell
go install golang.org/x/mobile/cmd/gomobile@latest
gomobile init
```

Для сборки под Android нужен NDK. Проверить:

```powershell
$env:ANDROID_NDK_HOME
```

Если пусто — указать путь к NDK из Android SDK, например:

```text
%LOCALAPPDATA%\Android\Sdk\ndk\<version>
```

На первом этапе можно не собирать своё Go-ядро, а использовать готовый
AAR/библиотеку AmneziaWG/CMFA. NDK/gomobile понадобятся, когда будем
интегрировать mihomo/AmneziaWG в MAUI.

## 6. Java/Android keystore

JDK ставится с workload. Проверить:

```powershell
keytool -help
```

Создать release keystore (не коммитить, хранить в секрете):

```powershell
keytool -genkeypair -v -keystore kiberkit-release.keystore `
  -alias kiberkit -keyalg RSA -keysize 2048 -validity 10000
```

Для GitHub Actions пароль/файл — в Secrets, не в репозитории.

## 7. Опционально

- **Android Studio** — удобный SDK Manager, AVD, logcat; не обязательна
  для MAUI, но полезна.
- **Inno Setup 6** — установщик WPF-приложения.
- **GitHub CLI** — релизы/артефакты.
- **Windows App SDK** — не нужен, если Windows остаётся на WPF; MAUI
  Windows (WinUI 3) мы не используем.

## 8. Проверка пустых проектов

Создать временную папку и проверить, что оба стека собираются:

```powershell
mkdir C:\Temp\kk-maui-test
cd C:\Temp\kk-maui-test

dotnet new sln -n Kiberkit.Test
dotnet new wpf -n Kiberkit.Windows.Wpf -f net10.0-windows
dotnet new maui -n Kiberkit.Android.Maui
dotnet sln add .\Kiberkit.Windows.Wpf\Kiberkit.Windows.Wpf.csproj
dotnet sln add .\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj

dotnet build .\Kiberkit.Windows.Wpf\Kiberkit.Windows.Wpf.csproj
dotnet build .\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj -f net10.0-android
```

Если Android-сборка требует Android SDK 36/JDK — проверить, что workload
видит их. Для MAUI Android можно собрать APK:

```powershell
dotnet publish .\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj `
  -f net10.0-android -c Release
```

## 9. Что прислать после установки

- вывод `dotnet --info`;
- вывод `dotnet workload list`;
- вывод `adb devices`;
- `go version`;
- ошибки сборки тестовых WPF/MAUI проектов, если будут.

По этим данным можно фиксировать версии и начинать solution
`Kiberkit.sln` с проектами Core/Windows/Android.

## 10. Важные ограничения

- MAUI Android — не WPF: UI будет отдельный, XAML не разделяется.
- `VpnService`, foreground service и JNI всё равно нативные.
- targetSdk для Play — 36; для GitHub/F-Droid можно APK без Play.
- Если MAUI Android окажется нестабильным (фон, VPN, уведомления) —
  переходим на Kotlin/Compose; сервер/API/профиль при этом не меняются.
- Windows-подпись — SignPath позже; Android — keystore/Play App Signing.

## 11. Proxmox VE

Proxmox-хост — Debian; **Visual Studio, WPF и MAUI на нём не
устанавливаются**. Нужна Windows 11 VM внутри Proxmox.

### VM

- Windows 11, q35, UEFI (OVMF), vTPM, Secure Boot;
- 8 vCPU, 16 ГБ RAM, 100+ ГБ SSD;
- VirtIO disk/network, VirtIO drivers, QEMU guest agent;
- доступ по RDP или SPICE.

### Android-эмулятор

Главное ограничение — **nested virtualization**:

- на хосте проверить:
  ```bash
  cat /sys/module/kvm_intel/parameters/nested   # Intel
  cat /sys/module/kvm_amd/parameters/nested     # AMD
  ```
- если `N`, включить nested virt и выставить CPU type `host`;
- в Windows VM включить Hyper-V/Windows Hypervisor Platform;
- если nested virt недоступен — эмулятор будет очень медленным или не
  запустится. Тогда собирать APK в VM, а тестировать на **физическом
  Android-телефоне** через USB-passthrough или `adb connect` по Wi-Fi.

### GPU

- GPU passthrough (VFIO) не обязателен для WPF/VS, но сильно помогает
  эмулятору и графике;
- без GPU Visual Studio работает через RDP/SPICE, Android-эмулятор —
  медленно;
- проброс GPU — отдельная сложная настройка, не начинать с неё.

### Ресурсы

- если VM 16 ГБ, на хосте желательно 32+ ГБ;
- Android-сборки и эмулятор требовательны к CPU/RAM/SSD;
- LXC-контейнер для Windows/VS не подходит.

### Практичный вариант

1. Windows 11 VM на Proxmox.
2. VS 2026 + workload .NET desktop/MAUI.
3. APK собирать в VM.
4. Тестировать на физическом телефоне; эмулятор — только если есть
   nested virt/GPU.
5. Proxmox-хост использовать для сервера/CI, а не как рабочую станцию
   с Visual Studio.

## 12. Windows Server 2025 VM

Да, но с оговорками.

- **Visual Studio 2026 официально поддерживает Windows Server 2025**
  Standard/Datacenter (с Desktop Experience). Server Core и Minimal
  Server Interface для IDE не подходят — там только Build Tools.
- WPF и .NET 10 на Server 2025 с Desktop Experience работают.
- MAUI/Android workload можно поставить; сборка APK, скорее всего,
  пойдёт. Но Android Emulator официально ориентирован на Windows
  10/11, а не Server; на Server 2025 он может работать через WHPX,
  но это не гарантировано.
- Практично: собирать APK в Server 2025 VM, а тестировать на физическом
  Android-телефоне. Эмулятор — только если есть nested virt и WHPX.
- Windows Server 2025 тяжелее Windows 11 для десктопной работы; дать
  VM 8 vCPU, 16 ГБ RAM, 100+ ГБ SSD.
- Если это Server Core — ставить VS бессмысленно; нужна отдельная
  Windows 11/Server 2025 Desktop Experience VM.
- Не ставить VS на боевой сервер с другими ролями: отдельная VM или
  снапшот.
