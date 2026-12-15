using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Diagnostics;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Mini;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Settings;
using Kiberkit.Core.Update;
using Kiberkit.Core.Windows.Core;
using Kiberkit.Core.Windows.Net;
using Kiberkit.Core.Windows.Security;
using Kiberkit.Core.Windows.Startup;

namespace Kiberkit.Windows.Wpf;

public sealed record MiniCheckRow(string Url, string Mode, int Code, double Time, string Error);

public partial class MainWindow : Window
{
    private const string AutostartName = "KiberkitMini";
    private const string ExitEventName = "KiberkitMini.Exit";

    private readonly string _root;
    private readonly SettingsStore _settingsStore;
    private readonly SecretStore _secrets;
    private readonly MihomoProcess _core;
    private readonly WinInetProxy _proxy;
    private readonly ObservableCollection<MiniCheckRow> _checks = [];
    private readonly DispatcherTimer _timer;
    private readonly MiniSettings _settings;
    private readonly EnrollmentClient _enrollment;
    private readonly EnrollmentStateStore _enrollmentState;
    private readonly ProfileInstaller _installer;

    private string? _profilePath;
    private bool _initializing;
    private bool _busy;
    private bool _polling;
    private int _ticks;
    private WinForms.NotifyIcon? _tray;
    private static readonly System.Reflection.MethodInfo? ShowTrayMenu =
        typeof(WinForms.NotifyIcon).GetMethod("ShowContextMenu",
            System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic);
    private bool _exiting;
    private UpdateManifest? _pendingUpdate;
    private UpdateService? _updateService;

    public MainWindow()
    {
        InitializeComponent();

        _root = Environment.GetEnvironmentVariable("KK_MINI_ROOT") is { Length: > 0 } custom
            ? custom
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit", "Mini");
        _settingsStore = new SettingsStore(Path.Combine(_root, "settings.json"));
        _secrets = new SecretStore(Path.Combine(_root, "data", "secret.txt"));
        _core = new MihomoProcess(_root);
        _proxy = new WinInetProxy(Path.Combine(_root, "data", "proxy-backup.json"));
        _settings = _settingsStore.Load();

        var enrollmentBase = Environment.GetEnvironmentVariable("KK_ENROLL_SERVER");
        _enrollment = new EnrollmentClient(
            new HttpClient { Timeout = TimeSpan.FromSeconds(30) },
            string.IsNullOrWhiteSpace(enrollmentBase) ? null : new Uri(enrollmentBase));
        _enrollmentState = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        _installer = new ProfileInstaller(_root);

        EnrollNameBox.Text = Environment.MachineName.ToLowerInvariant();
        VersionText.Text = "версия " + CurrentVersion;
        HeaderVersion.Text = "v" + CurrentVersion;
        ShowPage("power");
        CheckGrid.ItemsSource = _checks;

        _initializing = true;
        ProxyPortBox.Text = _settings.ProxyPort.ToString();
        DnsPortBox.Text = _settings.DnsPort.ToString();
        ApiPortBox.Text = _settings.ApiPort.ToString();
        ChkSystemProxy.IsChecked = _settings.SystemProxy;
        ChkAutostart.IsChecked = SafeAutostartEnabled();
        _initializing = false;

        try
        {
            _proxy.RestoreIfDead(_settings.ProxyPort);
        }
        catch (Exception ex)
        {
            StatusLine.Text = "proxy check: " + ex.Message;
        }

        Loaded += (_, _) =>
        {
            ResolveProfile();
            UpdateStatus();
            RefreshLogs();
            RefreshEnrollmentStatus();
        };

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
        _timer.Tick += async (_, _) =>
        {
            UpdateStatus();
            RefreshLogs();
            if (++_ticks % 4 == 0) await PollEnrollmentAsync();
        };
        _timer.Start();

        Closed += (_, _) =>
        {
            _timer.Stop();
            _tray?.Dispose();
            _core.Dispose();
            _proxy.Reset(_settings.ProxyPort);
        };

        InitializeTray();
        StartExitListener();
        Loaded += async (_, _) =>
        {
            await Task.Delay(1500);
            if (_settings.AutoStartCore && _profilePath is not null && !_core.GetStatus(_settings.ProxyPort).Running)
                await ConnectAsync();

            await Task.Delay(1500);
            if (_settings.SystemProxy && !_core.GetStatus(_settings.ProxyPort).Running)
            {
                UpdateStateText.Text = "проверка после подключения";
                return;
            }

            CheckUpdate_Click(this, new RoutedEventArgs());
        };
        Closing += (_, args) =>
        {
            if (_exiting) return;
            args.Cancel = true;
            Hide();
        };
    }

    private void Nav_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: string page }) ShowPage(page);
    }

    private void Header_Click(object sender, MouseButtonEventArgs e) => ShowPage("power");

    private void CardHeader_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not System.Windows.Controls.Button { Tag: string key }) return;
        var map = new Dictionary<string, (FrameworkElement Body, string Title)>
        {
            ["connect"] = (BodyConnect, "ПОДКЛЮЧЕНИЕ"),
            ["autostart"] = (BodyAutostart, "АВТОЗАПУСК"),
            ["settings"] = (BodySettings, "СОСТОЯНИЕ"),
            ["update"] = (BodyUpdate, "ОБНОВЛЕНИЕ"),
            ["enroll"] = (BodyEnroll, "РЕГИСТРАЦИЯ НА СЕРВЕРЕ"),
            ["report"] = (BodyReport, "ПРОВЕРКА ССЫЛОК"),
        };
        if (!map.TryGetValue(key, out var item)) return;

        var open = item.Body.Visibility != Visibility.Visible;
        item.Body.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
        ((System.Windows.Controls.Button)sender).Content = (open ? "[-] " : "[+] ") + item.Title;
    }

    private void ShowPage(string page)
    {
        var pages = new (string Key, FrameworkElement Page, System.Windows.Controls.Button? Button)[]
        {
            ("power", PagePower, NavPower),
            ("settings", PageConnect, NavSettings),
            ("profile", PageEnroll, NavProfile),
            ("diag", PageDiag, NavDiag),
        };

        foreach (var item in pages)
        {
            var active = item.Key == page;
            item.Page.Visibility = active ? Visibility.Visible : Visibility.Collapsed;
            if (item.Button is not null)
                item.Button.Style = (Style)FindResource(active ? "PrimaryButton" : "SecondaryButton");
        }

    }

    private async void RunDiagnostics()
    {
        if (_busy) return;
        await RunCheckAsync(proxyMode: true);
    }

    private void ReportUrl_Changed(object sender, TextChangedEventArgs e)
    {
        ReportUrlHint.Visibility = string.IsNullOrWhiteSpace(ReportUrlBox.Text)
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private async void Report_Click(object sender, RoutedEventArgs e)
    {
        var url = ReportUrlBox.Text.Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            ReportStatus.Text = "введите ссылку http(s)";
            return;
        }

        var profile = _profilePath is not null
            ? Path.GetFileNameWithoutExtension(_profilePath)
            : _settings.Profile;
        var tokenPath = Path.Combine(_root, "configs", profile, "device-token.txt");
        if (!File.Exists(tokenPath))
        {
            ReportStatus.Text = "нет токена устройства (сначала регистрация)";
            return;
        }

        ReportButton.IsEnabled = false;
        try
        {
            var directTask = ProbeLocalAsync(uri, proxyPort: null);
            var proxyTask = ProbeLocalAsync(uri, _settings.ProxyPort);
            await Task.WhenAll(directTask, proxyTask);

            var token = (await File.ReadAllTextAsync(tokenPath)).Trim();
            var ack = await _enrollment.SendReportAsync(token, new DiagnosticReport
            {
                Url = url,
                Proxy = proxyTask.Result,
                Direct = directTask.Result,
                Route = "client-link",
                ClientVersion = CurrentVersion,
            });

            var route = (ack.Route ?? string.Empty).ToUpperInvariant();
            var note = string.Empty;
            if (ResourceRuleApplier.TargetForRoute(route) is not null)
            {
                try
                {
                    var apply = await new ResourceRuleApplier().ApplyAsync(url, route, new AdminSettings(), liveRootOverride: _root);
                    if (apply.Changed.Count > 0) note = apply.Reloaded ? " · правило внесено" : " · правило внесено (перезапустите кит)";
                    else if (apply.Unchanged.Count > 0) note = " · правило уже в списке";
                }
                catch (Exception)
                {
                }
            }

            ReportStatus.Text = string.IsNullOrWhiteSpace(ack.Result)
                ? "ссылка отправлена"
                : "отправлено · " + ack.Result + note;
            ReportUrlBox.Text = "";
            ReportUrlHint.Visibility = Visibility.Visible;
        }
        catch (Exception ex)
        {
            ReportStatus.Text = "error: " + ex.Message;
        }
        finally
        {
            ReportButton.IsEnabled = true;
        }
    }

    private static async Task<ProbeResult> ProbeLocalAsync(Uri uri, int? proxyPort)
    {
        using var handler = proxyPort is int port
            ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{port}"), UseProxy = true }
            : new HttpClientHandler { UseProxy = false };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(10) };
        return await HttpProbe.ProbeAsync(client, uri);
    }

    private void InitializeTray()
    {
        _tray = new WinForms.NotifyIcon
        {
            Icon = LoadTrayIcon(),
            Text = "Kiberkit",
            Visible = true,
        };

        var menu = new WinForms.ContextMenuStrip();
        menu.Items.Add("Открыть", null, (_, _) => RestoreWindow());
        menu.Items.Add("Подключить", null, async (_, _) => await ConnectAsync());
        menu.Items.Add("Отключить", null, (_, _) => Disconnect());
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add("Выход", null, (_, _) =>
        {
            _exiting = true;
            Disconnect();
            if (_tray is not null) _tray.Visible = false;
            Close();
        });

        _tray.ContextMenuStrip = menu;
        _tray.MouseClick += (_, e) =>
        {
            // Right click opens the menu natively. A single left click must use the
            // same internal path, otherwise the menu is mispositioned and stays open.
            if (e.Button != WinForms.MouseButtons.Left) return;
            if (ShowTrayMenu is not null) ShowTrayMenu.Invoke(_tray, null);
            else menu.Show(WinForms.Cursor.Position);
        };
    }

    private void StartExitListener()
    {
        var thread = new Thread(() =>
        {
            try
            {
                using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, ExitEventName);
                signal.WaitOne();
                Dispatcher.BeginInvoke(() =>
                {
                    _exiting = true;
                    Disconnect();
                    Close();
                });
            }
            catch (Exception)
            {
            }
        })
        {
            IsBackground = true,
        };
        thread.Start();
    }

    private static System.Drawing.Icon LoadTrayIcon()
    {
        try
        {
            var path = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(path))
            {
                var icon = System.Drawing.Icon.ExtractAssociatedIcon(path);
                if (icon is not null) return icon;
            }
        }
        catch (Exception)
        {
        }

        return System.Drawing.SystemIcons.Application;
    }

    private void RestoreWindow()
    {
        Show();
        WindowState = WindowState.Normal;
        Activate();
    }

    private void ResolveProfile()
    {
        _profilePath = null;
        ProfileName.Text = "не найден";

        var directory = Path.Combine(_root, "configs");
        if (!Directory.Exists(directory))
        {
            StatusLine.Text = "нет папки configs: " + directory;
            return;
        }

        var files = Directory.GetFiles(directory, "*.yaml", SearchOption.AllDirectories)
            .Where(path => path.Contains(Path.DirectorySeparatorChar + "profiles" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (files.Length == 0) return;

        _profilePath = files.FirstOrDefault(path =>
            string.Equals(Path.GetFileNameWithoutExtension(path), _settings.Profile, StringComparison.OrdinalIgnoreCase)) ?? files[0];
        ProfileName.Text = Path.GetFileNameWithoutExtension(_profilePath);
    }

    private async void Connect_Click(object sender, RoutedEventArgs e) => await ConnectAsync();

    private async Task ConnectAsync()
    {
        if (_busy) return;
        if (!TryApplySettings()) return;

        try
        {
            SetBusy(true, "запуск ядра...");
            if (_profilePath is null)
            {
                ResolveProfile();
                if (_profilePath is null) throw new InvalidOperationException("профиль не найден в configs");
            }

            var text = File.ReadAllText(_profilePath);
            var keyPath = Path.Combine(_root, "data", "wg-private.key");
            string? key = null;
            if (File.Exists(keyPath))
            {
                LocalKeyProtector.Protect(keyPath);
                key = File.ReadAllText(keyPath).Trim();
            }

            var secret = _secrets.GetOrCreate();
            var built = RuntimeConfig.Build(text, _settings.ProxyPort, _settings.DnsPort, _settings.ApiPort, secret, key);

            var dataDir = Path.Combine(_root, "data");
            Directory.CreateDirectory(dataDir);
            var runtime = Path.Combine(dataDir, "runtime.yaml");
            File.WriteAllText(runtime, built.Yaml, new UTF8Encoding(false));

            var exe = FindCoreExe() ?? throw new InvalidOperationException("mihomo.exe не найден в core");
            var result = await _core.StartAsync(exe, runtime, _settings.ProxyPort, _settings.DnsPort, _settings.ApiPort, secret);

            _settings.Profile = Path.GetFileNameWithoutExtension(_profilePath);
            _settingsStore.Save(_settings);
            if (_settings.SystemProxy) _proxy.Set(_settings.ProxyPort);
        else _proxy.Reset(_settings.ProxyPort);

            StatusLine.Text = built.DnsListenFound
                ? $"подключено: v{result.Version}, pid {result.Pid}"
                : $"подключено: v{result.Version}, pid {result.Pid} (dns.listen не найден)";
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
            UpdateStatus();
            RefreshLogs();
        }
    }

    private void Disconnect_Click(object sender, RoutedEventArgs e) => Disconnect();

    private void Disconnect()
    {
        try
        {
            var stopped = _core.Stop(Path.Combine(_root, "core"));
            var reset = _proxy.Reset(_settings.ProxyPort);
            StatusLine.Text = "";
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }

        UpdateStatus();
        RefreshLogs();
    }

    private void Reload_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var reloaded = _settingsStore.Load();
            _settings.Profile = reloaded.Profile;
            _settings.SystemProxy = reloaded.SystemProxy;
            _settings.ProxyPort = reloaded.ProxyPort;
            _settings.DnsPort = reloaded.DnsPort;
            _settings.ApiPort = reloaded.ApiPort;
            ResolveProfile();
            StatusLine.Text = _profilePath is null ? "профиль не найден" : "профиль: " + Path.GetFileNameWithoutExtension(_profilePath);
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }

        UpdateStatus();
    }

    private void Save_Click(object sender, RoutedEventArgs e)
    {
        if (TryApplySettings()) StatusLine.Text = "настройки сохранены";
    }

    private bool TryApplySettings()
    {
        if (!TryReadPort(ProxyPortBox, "proxy", out var proxyPort) ||
            !TryReadPort(DnsPortBox, "dns", out var dnsPort) ||
            !TryReadPort(ApiPortBox, "api", out var apiPort))
        {
            return false;
        }

        _settings.ProxyPort = proxyPort;
        _settings.DnsPort = dnsPort;
        _settings.ApiPort = apiPort;
        _settings.SystemProxy = ChkSystemProxy.IsChecked == true;
        _settingsStore.Save(_settings);
        UpdateStatus();
        return true;
    }

    private bool TryReadPort(System.Windows.Controls.TextBox box, string name, out int port)
    {
        if (int.TryParse(box.Text.Trim(), out port) && port is >= 1 and <= 65535) return true;
        StatusLine.Text = $"порт {name} должен быть числом 1..65535";
        return false;
    }

    private void Autostart_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;

        try
        {
            if (ChkAutostart.IsChecked == true) Autostart.Set(AutostartName, AutostartCommand());
            else Autostart.Remove(AutostartName);
            StatusLine.Text = ChkAutostart.IsChecked == true ? "автозапуск включён" : "автозапуск выключен";
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
    }

    private static string AutostartCommand()
    {
        var exe = Process.GetCurrentProcess().MainModule?.FileName ?? string.Empty;
        return "\"" + exe + "\"";
    }

    private bool SafeAutostartEnabled()
    {
        try
        {
            return Autostart.IsEnabled(AutostartName);
        }
        catch (Exception)
        {
            return false;
        }
    }

    private void UpdateStatus()
    {
        var status = _core.GetStatus(_settings.ProxyPort);
        StatusDot.Fill = ResolveBrush(status.Running ? "SuccessBrush" : _busy ? "WarningBrush" : "DangerBrush");
        ConnectionStatusText.Text = status.Running ? "Подключено" : _busy ? "Выполняется..." : "Отключено";
        CoreState.Text = status.Running ? "работает" : "остановлено";
        CoreState.Foreground = ResolveBrush(status.Running ? "SuccessBrush" : "MuteBrush");
        ConnectButton.IsEnabled = !_busy && !status.Running;
        DisconnectButton.IsEnabled = !_busy && status.Running;

        if (_tray is not null) _tray.Text = $"Kiberkit — {(status.Running ? "connected" : "stopped")}";
    }

    private void RefreshLogs()
    {
        var lines = new List<string>();
        foreach (var name in new[] { "mihomo.out.log", "mihomo.err.log" })
        {
            var path = Path.Combine(_root, "logs", name);
            if (!File.Exists(path)) continue;
            try
            {
                lines.AddRange(File.ReadLines(path).TakeLast(30));
            }
            catch (IOException)
            {
            }
        }

        LogBox.Text = lines.Count == 0 ? "лог пуст" : string.Join("\n", lines);
        LogBox.ScrollToEnd();
    }

    private async void Enroll_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) return;

        var name = EnrollNameBox.Text.Trim();
        if (!System.Text.RegularExpressions.Regex.IsMatch(name, "^[A-Za-z0-9_-]{1,40}$"))
        {
            EnrollStatus.Text = "имя: латиница, цифры, - и _, до 40 символов";
            return;
        }

        try
        {
            SetBusy(true, "отправка заявки...");
            var (privateKey, publicKey) = WireGuardKeys.Generate();
            var keyPath = Path.Combine(_root, "data", "wg-private.key");
            Directory.CreateDirectory(Path.GetDirectoryName(keyPath)!);
            File.WriteAllText(keyPath, privateKey, Encoding.ASCII);
            LocalKeyProtector.Protect(keyPath);

            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            await service.StartAsync(name, Environment.MachineName, publicKey, Environment.OSVersion.VersionString, "0.3.0");
            EnrollStatus.Text = "заявка отправлена, ждём одобрения";
        }
        catch (Exception ex)
        {
            EnrollStatus.Text = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private async Task PollEnrollmentAsync()
    {
        if (_polling) return;

        var state = _enrollmentState.Load();
        if (state is null) return;
        if (state.Status == "approved" && _profilePath is not null) return;

        _polling = true;
        try
        {
            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            var result = await service.PollAsync();
            if (result.Installed && result.Install is not null)
            {
                _settings.Profile = result.Install.Name;
                _settings.SystemProxy = true;
                EnrollStatus.Text = "профиль установлен: " + result.Install.Name;
                ResolveProfile();
                UpdateStatus();
                StatusLine.Text = "профиль: " + result.Install.Name;
            }
            else
            {
                EnrollStatus.Text = "ожидает одобрения";
            }
        }
        catch (Exception ex)
        {
            EnrollStatus.Text = "ошибка опроса: " + ex.Message;
        }
        finally
        {
            _polling = false;
        }
    }

    private void RefreshEnrollmentStatus()
    {
        var state = _enrollmentState.Load();
        if (state is null)
        {
            EnrollStatus.Text = "заявка не отправлена";
            return;
        }

        EnrollNameBox.Text = state.Name;
        EnrollStatus.Text = state.Status switch
        {
            "approved" => "одобрено: " + state.Name,
            "rejected" => "заявка отклонена",
            _ => "ожидает одобрения: " + state.Name,
        };
    }

    private static string CurrentVersion =>
        (typeof(MainWindow).Assembly.GetName().Version ?? new Version(0, 0, 0)).ToString(3);

    private async void CheckUpdate_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            SetBusy(true, "проверка обновлений...");
            var server = Environment.GetEnvironmentVariable("KK_UPDATE_SERVER");
            if (string.IsNullOrWhiteSpace(server)) server = "https://kiberkit.duckdns.org/updates/windows";
            _updateService = UpdateService.FromServer(new HttpClient { Timeout = TimeSpan.FromSeconds(10) }, server);

            var manifest = await _updateService.FetchManifestAsync();
            if (UpdateService.CompareVersions(CurrentVersion, manifest.Version) > 0)
            {
                _pendingUpdate = manifest;
                UpdateStateText.Text = "доступно " + manifest.Version;
            }
            else
            {
                _pendingUpdate = null;
                UpdateStateText.Text = "обновлений нет";
            }
        }
        catch (Exception ex)
        {
            _pendingUpdate = null;
            UpdateStateText.Text = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private async void ApplyUpdate_Click(object sender, RoutedEventArgs e)
    {
        if (_pendingUpdate is null || _updateService is null) return;

        try
        {
            SetBusy(true, "скачивание обновления...");
            var zip = Path.Combine(Path.GetTempPath(), "kk-update", $"wpf-{_pendingUpdate.Version}.zip");
            UpdateProgress.Visibility = Visibility.Visible;
            UpdateProgress.Value = 0;
            var progress = new Progress<double>(value =>
            {
                UpdateProgress.Value = value;
                UpdateStateText.Text = $"скачивание {value:P0}";
            });
            await _updateService.DownloadAsync(_pendingUpdate, zip, progress);
            UpdateProgress.Visibility = Visibility.Collapsed;
            Disconnect();

            var exe = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "Kiberkit.Windows.Wpf.exe");
            var helperDir = Path.Combine(Path.GetTempPath(), "kk-update", "helper");
            if (Directory.Exists(helperDir)) Directory.Delete(helperDir, recursive: true);
            Directory.CreateDirectory(helperDir);
            foreach (var file in Directory.GetFiles(AppContext.BaseDirectory))
                File.Copy(file, Path.Combine(helperDir, Path.GetFileName(file)), overwrite: true);

            var startInfo = new ProcessStartInfo(Path.Combine(helperDir, Path.GetFileName(exe))) { UseShellExecute = false };
            startInfo.ArgumentList.Add("--apply-update");
            startInfo.ArgumentList.Add(zip);
            startInfo.ArgumentList.Add("--target");
            startInfo.ArgumentList.Add(AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar));
            startInfo.ArgumentList.Add("--wait-pid");
            startInfo.ArgumentList.Add(Environment.ProcessId.ToString());
            startInfo.ArgumentList.Add("--restart");
            Process.Start(startInfo);

            _exiting = true;
            if (_tray is not null) _tray.Visible = false;
            Close();
        }
        catch (Exception ex)
        {
            UpdateProgress.Visibility = Visibility.Collapsed;
            UpdateStateText.Text = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void SetBusy(bool busy, string? message = null)
    {
        _busy = busy;
        ReloadButton.IsEnabled = !busy;
        EnrollButton.IsEnabled = !busy;
        CheckUpdateButton.IsEnabled = !busy;
        ApplyUpdateButton.IsEnabled = !busy && _pendingUpdate is not null;
        if (message is not null) StatusLine.Text = message;
        else if (!busy) StatusLine.Text = "";
        UpdateStatus();
    }

    private string? FindCoreExe() => MihomoLocator.Find(_root, AppContext.BaseDirectory);

    private async void CheckProxy_Click(object sender, RoutedEventArgs e) => await RunCheckAsync(proxyMode: true);

    private async void CheckDirect_Click(object sender, RoutedEventArgs e) => await RunCheckAsync(proxyMode: false);

    private async Task RunCheckAsync(bool proxyMode)
    {
        var text = UrlBox.Text.Trim();
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            CheckStatus.Text = "нужен http(s) URL";
            return;
        }

        CheckStatus.Text = "проверка...";
        try
        {
            using var handler = proxyMode
                ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{_settings.ProxyPort}"), UseProxy = true }
                : new HttpClientHandler { UseProxy = false };
            using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(15) };

            var probe = await HttpProbe.ProbeAsync(client, uri);
            _checks.Insert(0, new MiniCheckRow(uri.ToString(), proxyMode ? "proxy" : "direct", probe.Http, probe.Time, probe.Error ?? string.Empty));
            CheckStatus.Text = $"{(proxyMode ? "proxy" : "direct")}: HTTP {probe.Http}  {probe.Time:0.000}s";
        }
        catch (Exception ex)
        {
            CheckStatus.Text = "error: " + ex.Message;
        }
    }

    private System.Windows.Media.Brush ResolveBrush(string key) => (System.Windows.Media.Brush)FindResource(key);
}
