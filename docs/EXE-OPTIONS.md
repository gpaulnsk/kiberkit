# Киберкит в формате EXE — варианты и анализ

Дата: 12.12.2026. Это исследование вариантов, без начала переписывания.
Текущий стек: PowerShell 5.1 + WinForms (Мини и Админ), Go-keygen,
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
| PowerShell + PS2EXE | как сейчас | малый | как сейчас | как сейчас | минимальные | не рекомендую |
| PowerShell + C#-лаунчер | лучше на 0.5–1 с | +5–20 МБ | как сейчас | как сейчас | низкие | компромисс |
| **C# WinForms (.NET 10)** | быстрый | 60–150 МБ self-contained | нативный трей | DataGridView | средние/высокие | **рекомендую** |
| C# WPF (.NET 10) | быстрый | 60–150 МБ | нужен пакет трея | DataGrid | выше | если нужен богатый UI |
| C# WinUI 3 | быстрый | 60–160 МБ | Win32-трей | есть | высокие | MSIX/упаковка сложнее |
| Go + Fyne/Wails | очень быстрый | 10–60 МБ | ограниченный/WebView | слабее | высокие | если нет .NET |
| Rust + Tauri | быстрый | 5–20 МБ + WebView2 | через плагины | web-таблицы | очень высокие | избыточно |
| Electron | средний | 100–200 МБ | web | web | высокие | не рекомендую |
| .NET MAUI/Avalonia | быстрый | 60–150 МБ | ограниченный | разное | высокие | не для этого проекта |

## 3. Вариант A — упаковка PowerShell

### Что установить

- Ничего нового: PowerShell 5.1 уже есть.
- Для PS2EXE: модуль `ps2exe` из PowerShell Gallery.
- Для установщика: Inno Setup 6 или 7-Zip SFX.

### Как реализовать

- `Invoke-ps2exe .\KiberkitMini.ps1 .\KiberkitMini.exe -noConsole`.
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
  src/Kiberkit.Mini/          — WinForms-трей и окно Мини
  src/Kiberkit.Admin/         — WinForms-админка
  tests/Kiberkit.Tests/       — xUnit
```

`Kiberkit.Core` — `net10.0-windows` (P/Invoke WinINet, реестр, процессы).

### Что переносим

| Сейчас | C# |
|---|---|
| `KiberkitMini.ps1` | `MiniHost`, `CoreManager`, `TrayApp` |
| `mini-window.ps1` | `MainForm` + `NotifyIcon` |
| `enroll-lib.ps1` / `enroll-window.ps1` | `EnrollmentService` + `EnrollForm` |
| `update-kit.ps1` | `UpdateService` (HttpClient, SHA256, ZipFile, backup) |
| `diagnose.ps1` | `DiagnosticsService` |
| `mini-lib.ps1` | `Settings`, `ProfileService`, `WinInetProxy`, `Autostart` |
| `admin-lib.ps1` | `ControlClient` (SSH.NET/HttpClient), `AdminForms` |
| `Start-Mini.cmd`, `*.vbs` | `KiberkitMini.exe` + HKCU Run |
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
dotnet publish src/Kiberkit.Mini -c Release -r win-x64 `
  --self-contained true -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true
```

Framework-dependent (меньше размер, нужен .NET Desktop Runtime):

```powershell
dotnet publish src/Kiberkit.Mini -c Release -r win-x64 `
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
- одна кодовая база C# для Мини и Админа;
- хорошая поддержка .NET 10 до 2028.

### Минусы

- переписывание UI и логики;
- нужен .NET 10 SDK/VS 2026;
- self-contained exe большой;
- надо заново проверить все сценарии (VPN, прокси, обновление,
  автозапуск, ключи);
- риск регрессий выше, чем у упаковки.

**Вывод:** лучший целевой вариант. Идти поэтапно: сначала Админ, потом
ядро Мини, потом UI.

## 5. Вариант C — гибрид: C#-лаунчер + PowerShell

### Что установить

- VS 2026 + .NET desktop workload (или только .NET 10 SDK).
- Ничего больше.

### Как реализовать

- C# WinForms-трей/лаунчер с иконкой и меню;
- по действию запускает текущие `KiberkitMini.ps1`/`enroll-window.ps1`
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

## 6. Вариант D — WPF вместо WinForms

- Плюсы: гибкая стилизация, анимации, современный UI, MVVM.
- Минусы: больше XAML, трей через `Hardcodet.NotifyIcon.Wpf`, больше
  работы; для утилиты с треем WinForms проще.
- Когда выбрать: если нужен действительно кастомный интерфейс и
  планируется развивать UI.

## 7. Вариант E — Go GUI

- **Fyne**: один exe, без .NET; но вид не нативный, таблицы/трей слабее.
- **Wails**: web-UI + Go, WebView2; красивый UI, но нужен WebView2 и
  frontend-стек.
- **systray**: только трей, без полноценного окна.
- Плюсы: Go уже в проекте, keygen и mihomo на Go; один бинарник.
- Минусы: админка с таблицами и формами на Go GUI — дорого; UI-полировка
  и доступность хуже; для 3–5 клиентов не оправдано.

## 8. Вариант F — Rust/Tauri, Electron, WinUI 3, MAUI

- **Tauri**: маленький exe + WebView2, но нужен Rust + Node/frontend;
  для одного Windows-приложения избыточно.
- **Electron**: большой размер и память; не для VPN-трея.
- **WinUI 3**: современный, но MSIX/Windows App SDK и трей через Win32;
  сложнее WinForms.
- **MAUI**: мобильно-ориентированный, не для настольного трея.
- **Avalonia**: кросс-платформенный C#, но проект Windows-only; лишний
  слой.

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
3. **Ядро Мини**: настройки, профили, запуск/остановка mihomo, системный
   прокси, автозапуск, updater, enrollment, диагностика.
4. **UI Мини**: трей, окно, статусы, локализация, тема `DESIGN.md`.
5. **Упаковка**: self-contained publish, Inno Setup, HKCU Run, uninstall.
6. **CI/релиз**: сборка, тесты, SHA256, GitHub Release; SignPath позже.
7. **Удаление PowerShell** из рантайма; скрипты оставить для миграции
   и старых клиентов.

### Ориентировочная трудоёмкость

- Админка: 1–2 недели;
- ядро Мини: 2–3 недели;
- UI Мини + полировка: 2–3 недели;
- упаковка/CI/тесты: 1–2 недели.

Оценка зависит от того, насколько полно переносить диагностику,
обновление и локализацию. Для 3–5 клиентов полный переезд может быть
избыточен; гибрид дешевле.

## 11. Рекомендация

Для текущего проекта:

1. **Целевой вариант — C# WinForms .NET 10**, поэтапно, начиная с
   админки.
2. **Быстрый промежуточный вариант — C#-лаунчер/трей** поверх текущей
   PowerShell-логики.
3. **Go GUI** — только если принципиально не хочется .NET и готовы
   мириться с более слабым UI админки.
4. **PS2EXE, Electron, MAUI, Tauri** — не рекомендую для этого проекта.
5. Сервер оставить на Python; C# только для Windows-клиента и админки.

## 12. Что проверить перед стартом

- [ ] На каких Windows работают клиенты (10/11; не 7/8).
- [ ] Нужен ли self-contained exe (большой, без runtime) или можно
      ставить .NET Desktop Runtime.
- [ ] Нужен ли администратору отдельный exe или можно оставить
      PowerShell-админку до миграции.
- [ ] Готовы ли поддерживать два стека на время перехода.
- [ ] Есть ли время на регрессию VPN/прокси/автозапуска.
- [ ] Кто будет подписывать релиз (SignPath позже).

## 13. Итог

- **Упаковка PS2EXE** — не даёт скорости и плохо подписывается.
- **Гибрид** — быстрый путь к EXE, но PowerShell остаётся.
- **C# WinForms .NET 10** — лучший баланс для Мини и Админа; требует
  VS 2026 + .NET desktop workload, но даёт настоящий EXE, трей,
  DataGridView, автозапуск и нормальную подпись.
- **Go/Rust GUI** — альтернативы, но UI и админка дороже.
- Серверная часть остаётся Python; её переписывание в C# не требуется.
