# Киберкит в формате EXE — варианты и анализ

Дата: 12.12.2026. Это исследование вариантов, без начала переписывания.
Текущий стек: PowerShell 5.1 + WinForms (Киберкит и Админ), Go-keygen,
готовый `mihomo.exe` (Go), серверный control plane на Python.

Сейчас на машине **нет** `dotnet` и Visual Studio, поэтому C#-варианты
потребуют установки. Go уже есть (`C:\Tools\Go`).

## 1. Что значит «сделать EXE»

Есть три разных задачи, их нельзя смешивать:

1. **Упаковка** текущих PowerShell-скриптов в `.exe` — скорость почти
   не меняется, PowerShell всё равно запускается.
2. **Гибрид** — C#-лаунчер/трей, который вызывает существующую
   PowerShell-логику. Быстро, но PowerShell остаётся.
3. **Переписывание** UI и логики на C#/Go/Rust — настоящий EXE без
   PowerShell. Дороже всего, но именно это убирает зависимость.

Скорость VPN от языка оболочки **не зависит**: её определяют `mihomo`
и сеть. EXE даёт быстрый старт, нормальный вид, подпись, автозапуск и
меньше проблем с ExecutionPolicy/антивирусами.

## 2. Сводная таблица вариантов

| Вариант | Скорость старта | Размер | UI/трей | Админ-таблицы | Трудозатраты | Итог |
|---|---|---|---|---|---|---|
| PowerShell + PS2EXE | как сейчас | малый | как сейчас | как сейчас | Киберкитмальные | не рекомендую |
| PowerShell + C#-лаунчер | лучше на 0.5–1 с | +5–20 МБ | как сейчас | как сейчас | низкие | компромисс |
| **C# WinForms (.NET 10)** | быстрый | 60–150 МБ self-contained | нативный трей | DataGridView | средние/высокие | **рекомендую** |
| C# WPF (.NET 10) | быстрый | 60–150 МБ | нужен пакет трея | DataGrid | выше | если нужен богатый UI |
| C# WinUI 3 | быстрый | 60–160 МБ | Win32-трей | есть | высокие | MSIX/упаковка сложнее |
| Go + Fyne/Wails | очень быстрый | 10–60 МБ | ограниченный/WebView | слабее | высокие | если нет .NET |
| Rust + Tauri | быстрый | 5–20 МБ + WebView2 | через плагины | web-таблицы | очень высокие | избыточно |
| Electron | средний | 100–200 МБ | web | web | высокие | не рекомендую |
| .NET MAUI/Avalonia | быстрый | 60–150 МБ | ограниченный | разное | высокие | не для этого проекта |

> Android/APK — **отдельная платформа**, не альтернатива Windows-EXE.
> Варианты и требования: `docs/ANDROID-APK-OPTIONS.md`.
> Единый проект Windows + Android + сервер: `docs/MULTIPLATFORM-PROJECT.md`.

## 3. Вариант A — упаковка PowerShell

### Что установить

- Ничего нового: PowerShell 5.1 уже есть.
- Для PS2EXE: модуль `ps2exe` из PowerShell Gallery.
- Для установщика: Inno Setup 6 или 7-Zip SFX.

### Как реализовать

- `Invoke-ps2exe .\Kiberkit.ps1 .\Kiberkit.exe -noConsole`.
- Либо C#-лаунчер, который запускает `powershell.exe -File ...` скрыто.
- Inno Setup собирает установщик, кладёт exe/скрипты, создаёт ярлык и
  HKCU Run.

### Плюсы

- быстро;
- можно получить иконку и один файл;
- не надо переписывать логику.

### Минусы

- внутри всё равно PowerShell;
- старт не быстрее, иногда медленнее;
- антивирусы часто ругают PS2EXE;
- ExecutionPolicy и политики всё равно могут мешать;
- подпись SignPath для такого файла менее полезна: это обёртка,
  а не честная сборка приложения.

**Вывод:** только как временный пилот, не как финальный формат.

## 4. Вариант B — C# WinForms на .NET 10 (рекомендуемый)

### Почему WinForms

- текущий UI уже WinForms, портировать проще всего;
- встроенный `NotifyIcon` для трея;
- `DataGridView` для админки;
- .NET 10 LTS (поддержка до 14.11.2028), VS 2026 его поддерживает;
- один `dotnet publish` — self-contained single-file exe.

### Что установить

- **Visual Studio 2026 Community**;
- workload **«.NET desktop development»** (WinForms/WPF, .NET SDK);
- **.NET 10 SDK** (ставится с workload);
- Windows 10/11 SDK (обычно в workload);
- Git (уже есть);
- по желанию **Inno Setup 6** для установщика;
- NuGet-пакеты по мере необходимости:
  - `YamlDotNet` — профили YAML;
  - `SSH.NET` (Renci.SshNet) — SSH из админки;
  - `BouncyCastle.Cryptography` — только если делать keygen на C#;
  - `xUnit` + `FluentAssertions` — тесты;
  - `Serilog`/`Microsoft.Extensions.Logging` — логи (опционально).

После установки проверить:

```powershell
dotnet --info
```

### Архитектура решения

```
Kiberkit.sln
  src/Kiberkit.Core/          — модели, JSON, YAML, HTTP, процессы, обновления
  src/Kiberkit.Kiberkit/          — WinForms-трей и окно Киберкит
  src/Kiberkit.Admin/         — WinForms-админка
  tests/Kiberkit.Tests/       — xUnit
```

`Kiberkit.Core` — `net10.0-windows` (P/Invoke WinINet, реестр, процессы).

### Что переносим

| Сейчас | C# |
|---|---|
| `Kiberkit.ps1` | `MiniHost`, `CoreManager`, `TrayApp` |
| `Kiberkit-window.ps1` | `MainForm` + `NotifyIcon` |
| `enroll-lib.ps1` / `enroll-window.ps1` | `EnrollmentService` + `EnrollForm` |
| `update-kit.ps1` | `UpdateService` (HttpClient, SHA256, ZipFile, backup) |
| `diagnose.ps1` | `DiagnosticsService` |
| `Kiberkit-lib.ps1` | `Settings`, `ProfileService`, `WinInetProxy`, `Autostart` |
| `admin-lib.ps1` | `ControlClient` (SSH.NET/HttpClient), `AdminForms` |
| `Start-Kiberkit.cmd`, `*.vbs` | `Kiberkit.exe` + HKCU Run |
| `kk-keygen.exe` | пока оставить Go-бинарник |

Ядро `mihomo.exe` остаётся отдельным процессом. Серверный Python не
трогаем — C# только на Windows-клиенте и админке.

### Ключевые технические места

- **System proxy**: P/Invoke `InternetSetOption`/WinINet + резервное
  копирование текущих настроек в JSON.
- **Core process**: `ProcessStartInfo` без окна, `-d data -f runtime.yaml`,
  pid-файл, проверка API `127.0.0.1:9090`, остановка с fallback `Kill`.
- **Single instance**: `Mutex` на пользователя.
- **Autostart**: HKCU `Run`, без службы и UAC.
- **Tray**: `NotifyIcon` + `ContextMenuStrip`, окно по двойному клику.
- **Private key ACL**: `FileSecurity`/`icacls`, ключ только у пользователя.
- **YAML**: шаблон + замена `__KK_LOCAL_KEY__`, `YamlDotNet` для проверки.
- **Enrollment**: `HttpClient`, JSON, polling, device token.
- **Updater**: SHA256, backup, распаковка во временную папку, замена,
  откат, перезапуск.
- **Diagnostics**: `HttpClient` через proxy и напрямую, DNS/TCP, JSON-отчёт.
- **Admin SSH**: `SSH.NET` вместо `ssh.exe`; admin API остаётся loopback.
- **Локализация**: словарь ru/en вместо `ru.txt` (или оставить файл).
- **Тема**: токены из `DESIGN.md`.

### Публикация

Self-contained (рекомендуется для клиентов, нет зависимости от runtime):

```powershell
dotnet publish src/Kiberkit.Kiberkit -c Release -r win-x64 `
  --self-contained true -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true
```

Framework-dependent (меньше размер, нужен .NET Desktop Runtime):

```powershell
dotnet publish src/Kiberkit.Kiberkit -c Release -r win-x64 `
  --self-contained false -p:PublishSingleFile=true
```

Ориентиры:

- self-contained single-file: ~70–150 МБ;
- framework-dependent: ~1–5 МБ + .NET Desktop Runtime;
- `PublishReadyToRun` ускоряет старт, но увеличивает размер;
- `PublishTrimmed` для WinForms **не использовать** — риск сломать
  reflection/дизайнер;
- подпись — позже через SignPath.

### Плюсы

- настоящий EXE без PowerShell;
- быстрый старт, нативный трей;
- проще подписать и обновлять;
- одна кодовая база C# для Киберкит и Админа;
- хорошая поддержка .NET 10 до 2028.

### Минусы

- переписывание UI и логики;
- нужен .NET 10 SDK/VS 2026;
- self-contained exe большой;
- надо заново проверить все сценарии (VPN, прокси, обновление,
  автозапуск, ключи);
- риск регрессий выше, чем у упаковки.

**Вывод:** лучший целевой вариант. Идти поэтапно: сначала Админ, потом
ядро Киберкит, потом UI.

## 5. Вариант C — гибрид: C#-лаунчер + PowerShell

### Что установить

- VS 2026 + .NET desktop workload (или только .NET 10 SDK).
- Ничего больше.

### Как реализовать

- C# WinForms-трей/лаунчер с иконкой и меню;
- по действию запускает текущие `Kiberkit.ps1`/`enroll-window.ps1`
  скрыто;
- автозапуск и системный прокси можно оставить в PowerShell.

### Плюсы

- быстро;
- нормальный exe/иконка/автозапуск;
- можно подписать лаунчер;
- не надо сразу переписывать VPN-логику.

### Минусы

- PowerShell остаётся;
- две технологии;
- обновления и ошибки всё ещё в скриптах;
- SignPath будет проверять сборку, а логика — вне exe.

**Вывод:** хороший промежуточный шаг, если нужен EXE быстро, но не
конечная цель.

## 6. Вариант D — WPF

### Что установить

- **Visual Studio 2026 Community**;
- workload **«.NET desktop development»**;
- **.NET 10 SDK** и Windows 10/11 SDK;
- NuGet:
  - `CommunityToolkit.Mvvm` — MVVM;
  - `Hardcodet.NotifyIcon.Wpf` — трей (в WPF нет встроенного `NotifyIcon`);
  - `Wpf.Ui` или `MahApps.Metro` — опционально, если нужен готовый набор стилей;
  - `YamlDotNet` — профили;
  - `SSH.NET` — SSH в админке;
  - `xUnit`/`FluentAssertions` — тесты.

### Как реализовать

- Проект: `net10.0-windows`, `<UseWPF>true</UseWPF>`.
- `App.xaml` + `MainWindow.xaml`; стили и токены из `DESIGN.md`.
- `Kiberkit.Core` общий с WinForms-вариантом: настройки, профили, процесс
  mihomo, прокси, обновление, enrollment, диагностика.
- Трей: `TaskbarIcon` из `Hardcodet.NotifyIcon.Wpf`, меню и окно по
  двойному клику.
- Один экземпляр: `Mutex`; автозапуск: HKCU `Run`; служба не нужна.
- Админка: `DataGrid` встроен, привязки MVVM, SSH.NET.
- Публикация: self-contained single-file, как у WinForms:
  `dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true`.
  `PublishTrimmed` не использовать; `PublishReadyToRun` — по желанию.

### Плюсы

- настоящий EXE, portable, без MSIX;
- гибкая стилизация, анимации, MVVM, нормальные таблицы;
- трей и автозапуск проще, чем в WinUI 3;
- можно сделать красивый интерфейс ближе к OpenCode-теме.

### Минусы

- больше XAML и кода, чем в WinForms;
- трей — сторонний пакет, а не first-party;
- UI-дизайнер и hot reload есть, но XAML требует времени;
- для 3–5 клиентов может быть избыточно.

**Вывод:** хороший компромисс, если хочется richer UI, но нужен
portable EXE и трей без MSIX.

## 6a. Вариант D2 — WinUI 3 (Windows App SDK)

### Что установить

- **Visual Studio 2026 Community**;
- workload **«Windows application development»** или компонент
  **Windows App SDK** (в зависимости от раскладки VS 2026);
- **.NET 10 SDK**, Windows 10/11 SDK;
- **Windows App SDK Runtime** (для framework-dependent; self-contained
  можно включить в пакет);
- NuGet:
  - `Microsoft.WindowsAppSDK`;
  - `CommunityToolkit.WinUI.Controls.DataGrid` (или актуальный пакет
    CommunityToolkit DataGrid для WinUI 3) — в WinUI 3 нет
    first-party `DataGridView`;
  - `H.NotifyIcon.WinUI` — трей, либо Win32 `Shell_NotifyIcon`;
  - `CommunityToolkit.Mvvm`;
  - `YamlDotNet`, `SSH.NET`, `xUnit`.

### Как реализовать

- WinUI 3 desktop-приложение: XAML, `NavigationView`, Mica/acrylic,
  Fluent-контролы.
- Админка: CommunityToolkit DataGrid; проверить сортировку, выделение,
  auto-size — по возможностям пакета.
- Трей: first-party решения нет; `H.NotifyIcon.WinUI` или P/Invoke
  `Shell_NotifyIcon`.
- Один экземпляр: `Mutex`/AppInstance.
- Автозапуск:
  - packaged/MSIX — `StartupTask` (пользователь может отключить в
    Task Manager);
  - unpackaged — HKCU `Run`.
- Деплой:
  - **MSIX** — обычный путь; пакет нужно подписывать (Store, SignPath
    или self-signed сертификат, которому пользователь должен доверять);
  - **unpackaged self-contained** — `WindowsPackageType=None`,
    `WindowsAppSDKSelfContained=true`; папка/редкий single-file,
    часть WinRT-функций может требовать package identity.
- Single-file для WinUI 3 — не основной сценарий; чаще MSIX или папка.

### Плюсы

- современный Fluent/Mica-интерфейс, нативный вид Windows 11;
- хорошие анимации и доступность;
- MSIX даёт управляемое обновление и identity;
- подходит, если проект будет в Microsoft Store.

### Минусы

- MSIX требует подписи; для бесплатной GitHub-раздачи это лишний барьер
  (self-signed сертификат, trust store, установка);
- нет first-party трея и DataGrid — сторонние пакеты;
- Windows App SDK runtime/упаковка сложнее;
- single-file/portable-сценарий хуже, чем у WPF/WinForms;
- больше времени на UI и упаковку.

**Вывод:** выбирать, только если проект будет Windows 11-only и/или
распространяться через Store/MSIX. Для текущего portable VPN-трея и
бесплатного GitHub это не лучший первый вариант.

### Сравнение WPF и WinUI 3

| Критерий | WPF | WinUI 3 |
|---|---|---|
| Установка | .NET desktop workload | + Windows App SDK |
| Формат поставки | portable EXE | MSIX или unpackaged |
| Трей | `Hardcodet.NotifyIcon.Wpf` | `H.NotifyIcon.WinUI`/Win32 |
| Таблицы | встроенный `DataGrid` | CommunityToolkit DataGrid |
| Стиль | свой XAML, MVVM | Fluent/Mica |
| Подпись | EXE, как WinForms | MSIX-пакет обязателен |
| GitHub-раздача | простая | сложнее из-за MSIX |
| Трудозатраты | средние | высокие |
| Когда выбирать | красивый portable EXE | Windows 11/Store/MSIX |

## 6b. Сторонние пакеты, Windows 10/11 и GitHub

«Сторонний пакет» — это NuGet-библиотека, которую вы подключаете через
`PackageReference`. На build она скачивается с nuget.org, компилируется
в приложение или кладётся рядом DLL; отдельно устанавливать её
пользователю не нужно.

- WPF: `CommunityToolkit.Mvvm`, `Hardcodet.NotifyIcon.Wpf` (или
  `H.NotifyIcon.Wpf`), `Wpf.Ui` (опционально), `YamlDotNet`, `SSH.NET`.
- WinUI 3: `Microsoft.WindowsAppSDK`, CommunityToolkit DataGrid,
  `H.NotifyIcon.WinUI`, `CommunityToolkit.Mvvm`, `YamlDotNet`, `SSH.NET`.
- Пакеты — обычные managed-библиотеки; на Windows 10/11 они работают
  в процессе приложения, если совместимы с целевым .NET 10. Отдельного
  «пакета в системе» нет.
- WinUI 3 дополнительно требует Windows App SDK Runtime (или
  self-contained); Mica/Fluent на Windows 10 может деградировать до
  fallback, но приложение работает. Киберкитмальную версию Windows 10
  проверить по выбранной версии Windows App SDK.
- WPF работает на Windows 10/11 через .NET 10 Windows Desktop; трей —
  Win32 `Shell_NotifyIcon` под капотом пакета.

GitHub:

- NuGet-пакеты сами по себе **не мешают** публикации; это стандарт для
  .NET-проектов.
- Добавить `packages.lock.json` и `NuGet.config` с package source mapping;
  в CI `dotnet restore --locked-mode`.
- Не коммитить `bin/`, `obj/`, `packages/`, скачанные DLL.
- Проверять лицензии: обычно MIT/Apache-2.0; добавить `NOTICE`/
  third-party notices. GPL-совместимость проверить, если проект GPL-3.0.
- Dependabot + `dotnet list package --vulnerable --include-transitive`;
  по желанию SBOM (CycloneDX).
- SignPath: managed NuGet-пакеты — нормально; главный вопрос — opaque
  бинарники вроде `mihomo.exe`, а не WPF-библиотеки.

Киберкитмальные зависимости:

- WPF + `System.Windows.Forms.NotifyIcon` (включить
  `<UseWindowsForms>true</UseWindowsForms>` вместе с WPF) — без
  стороннего трея;
- встроенный `DataGrid` — без DataGrid-пакета;
- профиль можно собирать шаблоном/строкой, без `YamlDotNet`;
- вместо `SSH.NET` — вызов `ssh.exe`.
- Тогда сторонних managed-пакетов почти не остаётся; WinUI 3 так не
  упростить — там трей и DataGrid всё равно требуют пакетов или Win32.

## 7. Вариант E — Go GUI: Fyne и Wails

### 7.1. Fyne

**Что установить:**

- Go (уже есть; Fyne требует Go 1.22+, для Wails v3 — Go 1.26+);
- **CGO** и компилятор C: на Windows — **MinGW-w64** (например, через MSYS2
  или TDM-GCC);
- Fyne CLI: `go install fyne.io/tools/cmd/fyne@latest`;
- по желанию Inno Setup/NSIS для установщика.

**Как реализовать:**

- UI на Go: `fyne.io/fyne/v2`, `widget.Table` для таблиц, `widget.List`,
  `dialog`, `theme`;
- трей встроен: `desktop.App.SetSystemTrayMenu` (с Fyne 2.2+);
- `fyne package -os windows` собирает exe без консоли и с иконкой;
- системный прокси — через `golang.org/x/sys/windows/registry` и WinINet
  syscall; автозапуск — HKCU `Run`;
- HTTP/JSON — stdlib; YAML — `gopkg.in/yaml.v3`; SSH —
  `golang.org/x/crypto/ssh`;
- keygen можно встроить в приложение на Go, отдельный exe не нужен;
  `mihomo.exe` остаётся внешним.

**Windows 10/11:**

- Fyne 2.6+ поддерживает Windows 10/11; Windows 7/8 больше не
  поддерживаются;
- используется OpenGL; на обычных ПК работает, в RDP/VM может
  потребоваться software rendering;
- CGO означает, что сборка Windows-бинарника требует MinGW.

**Поставка:**

- один exe ~20–40 МБ, без .NET runtime;
- установщик — Inno Setup/NSIS;
- подпись — обычный exe, SignPath подходит.

**Плюсы:** один язык Go, маленький exe, встроенный трей, без .NET/VS,
keygen рядом.  
**Минусы:** UI неродной, таблицы/формы слабее WPF, доступность ниже,
CGO/MinGW, меньше готовых админ-компонентов.

### 7.2. Wails v3

**Что установить:**

- Go 1.26+ (у вас 1.27.5);
- **Node.js LTS** + npm/pnpm (frontend);
- **WebView2 Runtime** — обычно уже есть в Windows 10/11 (через Edge);
- Wails CLI v3 (`go install github.com/wailsapp/wails/v3/cmd/wails3@latest`
  или актуальная команда);
- по желанию Inno Setup.

**Как реализовать:**

- Go-бэкенд + HTML/CSS/JS frontend (React/Vue/Svelte/vanilla);
- таблицы — Tabulator/AG Grid или обычная HTML-таблица; админка
  выглядит современно;
- трей в Wails v3 встроен: `app.SystemTray.New()`;
- системный прокси/автозапуск/процессы — на Go; frontend общается с Go
  через bindings;
- `wails3 build` собирает exe; WebView2 используется как runtime;
- keygen можно встроить в Go; `mihomo.exe` остаётся внешним.

**Windows 10/11:**

- Wails v2/v3: Киберкитмум Windows 10 1909+, полноценно — 19041+;
- нужен WebView2; на Windows 11 он есть, на Windows 10 — обычно есть,
  иначе установщик должен его поставить;
- UI — это WebView2, не нативные контролы; поведение зависит от версии
  WebView2.

**Поставка:**

- exe ~10–30 МБ + WebView2 (системный) или больше при bundling;
- один exe/папка, без MSIX;
- подпись — обычный exe, SignPath подходит.

**Плюсы:** современный UI, удобные web-таблицы для админки, Go-бэкенд,
встроенный трей v3, без .NET.  
**Минусы:** два стека (Go + JS), Node/npm, WebView2, больше зависимостей
и attack surface, UI не нативный, сложнее CI и воспроизводимость.

### 7.3. Сравнение WPF / Fyne / Wails

| Критерий | WPF | Fyne | Wails v3 |
|---|---|---|---|
| Установка | VS 2026 + .NET 10 | Go + MinGW/CGO | Go + Node + WebView2 |
| Язык UI | C#/XAML | Go | HTML/CSS/JS + Go |
| Windows 10/11 | .NET 10 | Fyne 2.6+ | Win10 1909+/19041+ |
| Трей | WinForms NotifyIcon/пакет | встроен | встроен (v3) |
| Админ-таблицы | встроенный DataGrid | widget.Table, слабее | web-таблица, сильно |
| Вид | нативный/кастомный | кастомный, неродной | web, современный |
| Размер | 70–150 МБ self-contained | 20–40 МБ | 10–30 МБ + WebView2 |
| Runtime | .NET (self-contained опционально) | нет | WebView2 |
| GitHub | NuGet, стандарт | Go modules | Go modules + npm |
| SignPath | exe | exe | exe |
| Трудозатраты | средние | средние/высокие | средние |
| Основной риск | переписывание C# | слабый UI админки | WebView2/JS-стек |

## 8. Вариант F — Rust/Tauri, Electron, MAUI

- **Tauri**: маленький exe + WebView2, но нужен Rust + Node/frontend;
  для одного Windows-приложения избыточно.
- **Electron**: большой размер и память; не для VPN-трея.
- **MAUI**: мобильно-ориентированный, не для настольного трея.
- **Avalonia**: кросс-платформенный C#, но проект Windows-only; лишний
  слой.
- **WinUI 3** рассмотрен отдельно в разделе 6a.

## 9. Что установить — итог

### Если идти в C# (рекомендуется)

1. **Visual Studio 2026 Community**.
2. Workload **«.NET desktop development»**.
3. **.NET 10 SDK** (в составе workload; LTS до 14.11.2028).
4. Windows 10/11 SDK (в составе workload).
5. Git (уже есть).
6. По желанию: **Inno Setup 6** для установщика.
7. NuGet: `YamlDotNet`, `SSH.NET`, `xUnit`, `FluentAssertions` (позже —
   по необходимости).

### Если гибрид

- достаточно .NET 10 SDK (можно без полной VS), но VS удобнее для
  WinForms-дизайнера.

### Если Go GUI

- Go уже есть;
- `go install fyne.io/fyne/v2/cmd/fyne@latest` или Wails CLI + Node.js;
- GUI-библиотека и WebView2.

### Если Rust/Tauri

- Rust toolchain, Node.js, Tauri CLI, WebView2 — не рекомендую сейчас.

## 10. Поэтапный план для C#-варианта

1. **Solution + Core**: модели, JSON, YAML, процессы, HTTP, тесты.
2. **Админка на C#**: WinForms, SSH.NET/HttpClient, заявки/клиенты/отчёты.
   Риск для VPN нулевой, можно проверить стек.
3. **Ядро Киберкит**: настройки, профили, запуск/остановка mihomo, системный
   прокси, автозапуск, updater, enrollment, диагностика.
4. **UI Киберкит**: трей, окно, статусы, локализация, тема `DESIGN.md`.
5. **Упаковка**: self-contained publish, Inno Setup, HKCU Run, uninstall.
6. **CI/релиз**: сборка, тесты, SHA256, GitHub Release; SignPath позже.
7. **Удаление PowerShell** из рантайма; скрипты оставить для миграции
   и старых клиентов.

### Ориентировочная трудоёмкость

- Админка: 1–2 недели;
- ядро Киберкит: 2–3 недели;
- UI Киберкит + полировка: 2–3 недели;
- упаковка/CI/тесты: 1–2 недели.

Оценка зависит от того, насколько полно переносить диагностику,
обновление и локализацию. Для 3–5 клиентов полный переезд может быть
избыточен; гибрид дешевле.

## 11. Рекомендация

Для текущего проекта:

1. **Целевой вариант — C# WinForms .NET 10**, поэтапно, начиная с
   админки.
2. **WPF** — если нужен более кастомный UI, но всё ещё portable EXE и
   трей; это разумный второй вариант.
3. **WinUI 3** — только если проект будет Windows 11-only или
   распространяться через Store/MSIX.
4. **Wails v3** — если хочется современный web-UI и админку без .NET,
   но готовы к Go + Node + WebView2.
5. **Fyne** — если нужен один Go-бинарник и встроенный трей, а простого
   UI админки достаточно.
6. **Быстрый промежуточный вариант — C#-лаунчер/трей** поверх текущей
   PowerShell-логики.
7. **PS2EXE, Electron, MAUI, Tauri** — не рекомендую для этого проекта.
8. Сервер оставить на Python; C# только для Windows-клиента и админки.

## 12. Что проверить перед стартом

- [ ] На каких Windows работают клиенты (10/11; не 7/8).
- [ ] Нужен ли self-contained exe (большой, без runtime) или можно
      ставить .NET Desktop Runtime.
- [ ] Нужен ли адКиберкитстратору отдельный exe или можно оставить
      PowerShell-админку до миграции.
- [ ] Готовы ли поддерживать два стека на время перехода.
- [ ] Есть ли время на регрессию VPN/прокси/автозапуска.
- [ ] Кто будет подписывать релиз (SignPath позже).

## 13. Итог

- **Упаковка PS2EXE** — не даёт скорости и плохо подписывается.
- **Гибрид** — быстрый путь к EXE, но PowerShell остаётся.
- **C# WinForms .NET 10** — лучший баланс для Киберкит и Админа; требует
  VS 2026 + .NET desktop workload, но даёт настоящий EXE, трей,
  DataGridView, автозапуск и нормальную подпись.
- **WPF** — богаче UI, но больше XAML; остаётся portable EXE, трей через
  пакет.
- **WinUI 3** — современный Fluent, но MSIX/подпись/трей/DataGrid сложнее;
  только для Windows 11/Store.
- **Fyne** — лёгкий Go-EXE с треем, но админ-таблицы и нативный вид слабее.
- **Wails v3** — современный web-UI и хорошие таблицы, но Go + Node +
  WebView2 и больше зависимостей.
- **Go/Rust GUI** — альтернативы, но UI и админка дороже.
- Серверная часть остаётся Python; её переписывание в C# не требуется.
