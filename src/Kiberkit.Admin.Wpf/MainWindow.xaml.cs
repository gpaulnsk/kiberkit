using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Diagnostics;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Update;
using Kiberkit.Core.Windows.Startup;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;

namespace Kiberkit.Admin.Wpf;

public partial class MainWindow : Window
{
    private readonly AdminSettings _legacySettings;
    private readonly AdminMainViewModel _vm;
    private readonly string _settingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit", "Admin", "settings.json");

    private UpdateService? _updateService;
    private UpdateManifest? _pendingUpdate;
    private WinForms.NotifyIcon? _tray;
    private bool _exiting;
    private const string AdminAutostartName = "KiberkitAdmin";
    private static readonly MethodInfo? ShowTrayMenu =
        typeof(WinForms.NotifyIcon).GetMethod("ShowContextMenu",
            BindingFlags.Instance | BindingFlags.NonPublic);

    public MainWindow()
    {
        InitializeComponent();
        HeaderVersion.Text = "v" + CurrentVersion;
        _legacySettings = new AdminSettingsStore(_settingsPath).Load();
        var serversPath = Path.Combine(Path.GetDirectoryName(_settingsPath)!, "servers.json");
        _vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = new ServerRegistryStore(serversPath),
            LegacySettings = _legacySettings,
            AdminVersion = CurrentVersion,
            ClientFactory = profile => Task.FromResult<IAdminServerClient>(
                new KkctlClient(new ProcessCommandRunner(), SettingsFor(profile))),
            DeploymentFactory = profile => new ServerDeployService(new ProcessCommandRunner(), profile),
            Confirm = Confirm,
            ProbeFactory = BuildAdminProbesAsync,
            LocalRuleApplier = ApplyLocalRuleAsync,
        });
        DataContext = _vm;
        _vm.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName == nameof(AdminMainViewModel.JoinQrPng)) UpdateQrImage();
        };
        UpdateQrImage();

        ChkAdminAutostart.IsChecked = SafeAdminAutostartEnabled();
        InitializeTray();
        Closing += (_, args) =>
        {
            if (_exiting) return;
            args.Cancel = true;
            Hide();
        };
        Loaded += (_, _) =>
        {
            if (Environment.GetCommandLineArgs().Contains("--tray", StringComparer.OrdinalIgnoreCase))
                Hide();
        };
        foreach (var grid in new[] { RequestsGrid, ClientsGrid, ReportsGrid, CheckGrid })
            foreach (var column in grid.Columns)
                column.Width = DataGridLength.Auto;
        _vm.Clients.CollectionChanged += (_, _) => ScheduleTableLayout();
        _vm.Requests.CollectionChanged += (_, _) => ScheduleTableLayout();
        _vm.Reports.CollectionChanged += (_, _) => ScheduleTableLayout();
        _vm.Checks.CollectionChanged += (_, _) => ScheduleTableLayout();
        SizeChanged += (_, _) => ScheduleTableLayout();
        Loaded += (_, _) => ScheduleTableLayout();
        Loaded += OnLoaded;
    }

    private static string CurrentVersion =>
        (typeof(MainWindow).Assembly.GetName().Version ?? new Version(0, 0, 0)).ToString(3);

    private void UpdateQrImage()
    {
        var png = _vm.JoinQrPng;
        if (png is null || png.Length == 0)
        {
            JoinQrImage.Source = null;
            return;
        }
        using var stream = new MemoryStream(png);
        var image = new BitmapImage();
        image.BeginInit();
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.StreamSource = stream;
        image.EndInit();
        image.Freeze();
        JoinQrImage.Source = image;
    }

    private void CopyJoinUrl_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(_vm.JoinUrl)) return;
        try { Clipboard.SetText(_vm.JoinUrl); _vm.StatusLine = "QR-ссылка скопирована"; }
        catch (Exception ex) { _vm.StatusLine = "буфер обмена: " + ex.Message; }
    }

    private void CopyJoinLink_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(_vm.JoinWindowsLink)) return;
        try { Clipboard.SetText(_vm.JoinWindowsLink); _vm.StatusLine = "ссылка kiberkit://enroll скопирована"; }
        catch (Exception ex) { _vm.StatusLine = "буфер обмена: " + ex.Message; }
    }

    private AdminSettings SettingsFor(ServerProfile profile) => AdminSettings.Normalize(new AdminSettings
    {
        VpsHost = profile.Host,
        SshUser = profile.SshUser,
        SshPort = profile.SshPort,
        SshKeyPath = profile.SshKeyPath,
        RemoteDir = profile.RemoteDir,
        RepoPath = _legacySettings.RepoPath,
        ProxyPort = _legacySettings.ProxyPort,
    });

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        ShowPanel("server");
        if (Environment.GetEnvironmentVariable("KK_ADMIN_NO_REFRESH") == "1")
        {
            _vm.StatusLine = "screenshot mode";
            return;
        }
        await _vm.InitializeAsync();
        ScheduleTableLayout();
    }

    public void ShowPage(string key)
    {
        ShowPanel(key);
        var nav = key switch
        {
            "clients" or "requests" or "reports" => NavClients,
            "check" => NavCheck,
            _ => NavServer,
        };
        nav.IsChecked = true;
    }

    private void Nav_Checked(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded) return;
        ShowPanel((sender as RadioButton)?.Tag as string ?? "server");
    }

    private void ShowPanel(string key)
    {
        if (key is "requests" or "reports") key = "clients";
        var panels = new (string Key, UIElement Panel, string Title, string Subtitle)[]
        {
            ("server", ServerPanel, "КИБЕРКИТ СЕРВЕР", "ssh / amneziawg"),
            ("clients", ClientsPanel, "КЛИЕНТЫ", "clients / requests / reports"),
            ("check", CheckPanel, "ДИАГНОСТИКА", "routes / sites"),
        };

        foreach (var (panelKey, panel, _, _) in panels)
        {
            panel.Visibility = panelKey == key ? Visibility.Visible : Visibility.Collapsed;
        }

        var selected = panels.FirstOrDefault(p => p.Key == key);
        PageTitle.Text = selected.Title ?? "СЕРВЕР";
        PageSubtitle.Text = selected.Subtitle ?? string.Empty;
    }

    private void CardHeader_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string key }) return;
        var map = new Dictionary<string, (FrameworkElement Body, string Title)>
        {
            ["adminUpdate"] = (AdminUpdateBody, "ОБНОВЛЕНИЕ"),
            ["adminAutostart"] = (AdminAutostartBody, "АВТОЗАГРУЗКА"),
            ["clients"] = (ClientsBody, "КЛИЕНТЫ"),
            ["requests"] = (RequestsBody, "ЗАЯВКИ НА РЕГИСТРАЦИЮ"),
            ["reports"] = (ReportsBody, "ОТЧЁТЫ"),
            ["check"] = (CheckBody, "ПРОВЕРКА ССЫЛОК"),
        };
        if (!map.TryGetValue(key, out var item)) return;

        var open = item.Body.Visibility != Visibility.Visible;
        item.Body.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
        ((Button)sender).Content = (open ? "[-] " : "[+] ") + item.Title;
    }

    private bool Confirm(string message)
    {
        var warning = message.StartsWith("ВНИМАНИЕ", StringComparison.OrdinalIgnoreCase);
        return MessageBox.Show(this, message, "КИБЕРКИТ АДМИН", MessageBoxButton.YesNo,
            warning ? MessageBoxImage.Warning : MessageBoxImage.Question) == MessageBoxResult.Yes;
    }

    private static async Task<ProbeResult> ProbeLocalAsync(Uri uri, int? proxyPort)
    {
        using var handler = proxyPort is int port
            ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{port}"), UseProxy = true }
            : new HttpClientHandler { UseProxy = false };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(10) };
        return await HttpProbe.ProbeAsync(client, uri);
    }

    private async Task<AdminReportProbes> BuildAdminProbesAsync(Uri uri)
    {
        var directTask = ProbeLocalAsync(uri, null);
        var proxyTask = ProbeLocalAsync(uri, _legacySettings.ProxyPort);
        var warpTask = ResourceRuleApplier.ProbeViaGroupAsync("WARP", uri.ToString(), 8000);
        await Task.WhenAll(directTask, proxyTask, warpTask);
        return new AdminReportProbes
        {
            Direct = directTask.Result,
            Proxy = proxyTask.Result,
            Warp = warpTask.Result,
        };
    }

    private async Task<string> ApplyLocalRuleAsync(string url, string route)
    {
        try
        {
            var apply = await new ResourceRuleApplier().ApplyAsync(url, route, _legacySettings);
            if (apply.Changed.Count > 0)
            {
                return apply.Reloaded
                    ? $"{apply.Rule}: добавлено, кит перезагружен"
                    : $"{apply.Rule}: добавлено, кит не перезагружен ({apply.Detail})";
            }
            if (apply.Unchanged.Count > 0) return $"{apply.Rule}: уже в списке";
            return $"{apply.Rule}: не применено ({string.Join("; ", apply.Skipped)})";
        }
        catch (Exception ex)
        {
            return "локальное правило: error: " + ex.Message;
        }
    }

    private async void CheckAdminUpdate_Click(object sender, RoutedEventArgs e)
    {
        CheckAdminUpdateButton.IsEnabled = false;
        try
        {
            var server = Environment.GetEnvironmentVariable("KK_ADMIN_UPDATE_SERVER");
            if (string.IsNullOrWhiteSpace(server)) server = "https://kiberkit.duckdns.org/updates/admin";
            _updateService = UpdateService.FromServer(new HttpClient { Timeout = TimeSpan.FromSeconds(15) }, server);
            AdminUpdateStatus.Text = "проверка...";
            var manifest = await _updateService.FetchManifestAsync();
            if (UpdateService.CompareVersions(CurrentVersion, manifest.Version) > 0)
            {
                _pendingUpdate = manifest;
                AdminUpdateStatus.Text = $"доступна версия {manifest.Version}";
                ApplyAdminUpdateButton.IsEnabled = true;
            }
            else
            {
                _pendingUpdate = null;
                AdminUpdateStatus.Text = "обновлений нет";
                ApplyAdminUpdateButton.IsEnabled = false;
            }
        }
        catch (Exception ex)
        {
            AdminUpdateStatus.Text = "error: " + ex.Message;
        }
        finally
        {
            CheckAdminUpdateButton.IsEnabled = true;
        }
    }

    private async void ApplyAdminUpdate_Click(object sender, RoutedEventArgs e)
    {
        if (_pendingUpdate is null || _updateService is null) return;
        if (MessageBox.Show(this,
                $"ВНИМАНИЕ! Обновить Киберкит Админ до {_pendingUpdate.Version}?\n\nФайлы приложения будут перезаписаны, приложение перезапустится. Незавершённые операции будут прерваны.",
                "КИБЕРКИТ АДМИН", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
            return;

        CheckAdminUpdateButton.IsEnabled = false;
        ApplyAdminUpdateButton.IsEnabled = false;
        AdminUpdateProgress.Visibility = Visibility.Visible;
        AdminUpdateProgress.Value = 0;
        try
        {
            var dir = Path.Combine(Path.GetTempPath(), "kk-admin-update");
            Directory.CreateDirectory(dir);
            var zip = Path.Combine(dir, $"admin-{_pendingUpdate.Version}.zip");
            var progress = new Progress<double>(value =>
            {
                AdminUpdateProgress.Value = value;
                AdminUpdateStatus.Text = $"скачивание {value:P0}";
            });
            await _updateService.DownloadAsync(_pendingUpdate, zip, progress);
            AdminUpdateProgress.Value = 1;
            AdminUpdateStatus.Text = "запускаю обновление...";

            var exe = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "Kiberkit.Admin.Wpf.exe");
            var helperDir = Path.Combine(dir, "helper");
            if (Directory.Exists(helperDir)) Directory.Delete(helperDir, true);
            Directory.CreateDirectory(helperDir);
            foreach (var file in Directory.GetFiles(AppContext.BaseDirectory))
                File.Copy(file, Path.Combine(helperDir, Path.GetFileName(file)), true);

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
            System.Windows.Application.Current.Shutdown();
        }
        catch (Exception ex)
        {
            AdminUpdateProgress.Visibility = Visibility.Collapsed;
            AdminUpdateStatus.Text = "error: " + ex.Message;
            CheckAdminUpdateButton.IsEnabled = true;
            ApplyAdminUpdateButton.IsEnabled = true;
        }
    }

    private void AdminAutostart_Changed(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded) return;

        try
        {
            var exe = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "Kiberkit.Admin.Wpf.exe");
            if (ChkAdminAutostart.IsChecked == true)
                Autostart.Set(AdminAutostartName, "\"" + exe + "\" --tray");
            else
                Autostart.Remove(AdminAutostartName);

            _vm.StatusLine = ChkAdminAutostart.IsChecked == true
                ? "автозапуск Киберкит Админ включён"
                : "автозапуск Киберкит Админ выключен";
        }
        catch (Exception ex)
        {
            _vm.StatusLine = "error: " + ex.Message;
        }
    }

    private bool SafeAdminAutostartEnabled()
    {
        try
        {
            return Autostart.IsEnabled(AdminAutostartName);
        }
        catch (Exception)
        {
            return false;
        }
    }

    private void InitializeTray()
    {
        _tray = new WinForms.NotifyIcon
        {
            Icon = LoadTrayIcon(),
            Text = "Киберкит Админ v" + CurrentVersion,
            Visible = true,
        };

        var menu = new WinForms.ContextMenuStrip();
        menu.Items.Add("Открыть", null, (_, _) => RestoreWindow());
        menu.Items.Add("Скрыть", null, (_, _) => Hide());
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add("Выход", null, (_, _) =>
        {
            _exiting = true;
            if (_tray is not null) _tray.Visible = false;
            Close();
        });

        _tray.ContextMenuStrip = menu;
        _tray.MouseClick += (_, e) =>
        {
            if (e.Button != WinForms.MouseButtons.Left) return;
            if (ShowTrayMenu is not null) ShowTrayMenu.Invoke(_tray, null);
            else menu.Show(WinForms.Cursor.Position);
        };
    }

    private void RestoreWindow()
    {
        Show();
        WindowState = WindowState.Normal;
        Activate();
        Topmost = true;
        Topmost = false;
    }

    private static Drawing.Icon LoadTrayIcon()
    {
        try
        {
            var path = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(path))
            {
                var icon = Drawing.Icon.ExtractAssociatedIcon(path);
                if (icon is not null) return icon;
            }
        }
        catch (Exception)
        {
        }

        return Drawing.SystemIcons.Application;
    }

    public string DescribeGrid()
    {
        var sb = new System.Text.StringBuilder();
        sb.AppendLine($"grid={RequestsGrid.ActualWidth:0}x{RequestsGrid.ActualHeight:0} header={RequestsGrid.ColumnHeaderHeight}");
        foreach (var column in RequestsGrid.Columns)
            sb.AppendLine($"{column.Header}: width={column.Width} actual={column.ActualWidth:0} min={column.MinWidth:0}");
        return sb.ToString();
    }

    private void ScheduleTableLayout()
    {
        if (!IsLoaded) return;
        Dispatcher.BeginInvoke(new Action(ApplyTableLayout), DispatcherPriority.ContextIdle);
    }

    private void ApplyTableLayout()
    {
        if (!IsLoaded) return;
        var fontFamily = (FontFamily)FindResource("UiFont");
        var dpi = VisualTreeHelper.GetDpi(this).PixelsPerDip;

        double Measure(string? text, double fontSize, FontWeight weight)
        {
            if (string.IsNullOrEmpty(text)) return 0;
            var formatted = new FormattedText(
                text,
                System.Globalization.CultureInfo.CurrentCulture,
                FlowDirection.LeftToRight,
                new Typeface(fontFamily, FontStyles.Normal, weight, FontStretches.Normal),
                fontSize,
                Brushes.White,
                dpi);
            return formatted.WidthIncludingTrailingWhitespace;
        }

        var grids = new[] { ClientsGrid, RequestsGrid, ReportsGrid, CheckGrid };
        var naturalWidths = new List<double[]>();
        var verticalScroll = new List<bool>();
        var scrollbar = SystemParameters.VerticalScrollBarWidth;
        double maxDesired = 0;

        foreach (var grid in grids)
        {
            var items = grid.ItemsSource?.Cast<object>().ToList() ?? new List<object>();
            var widths = new double[grid.Columns.Count];
            for (var i = 0; i < grid.Columns.Count; i++)
            {
                var column = grid.Columns[i];
                var width = Measure(column.Header?.ToString(), 10, FontWeights.Bold) + 20;
                if (column is DataGridBoundColumn boundColumn &&
                    boundColumn.Binding is System.Windows.Data.Binding binding &&
                    binding.Path?.Path is { Length: > 0 } path)
                {
                    var format = binding.StringFormat;
                    foreach (var item in items)
                    {
                        var value = item.GetType().GetProperty(path)?.GetValue(item);
                        string? text;
                        if (value is null) text = string.Empty;
                        else if (!string.IsNullOrEmpty(format))
                        {
                            try { text = string.Format(System.Globalization.CultureInfo.CurrentCulture, format, value); }
                            catch (FormatException) { text = value.ToString(); }
                        }
                        else text = value.ToString();
                        width = Math.Max(width, Measure(text, 11, FontWeights.Normal) + 20);
                    }
                }
                widths[i] = Math.Ceiling(Math.Max(36, width));
            }

            var gridHeight = grid.ActualHeight;
            if (double.IsNaN(gridHeight) || gridHeight <= 0) gridHeight = 400;
            var needsScroll = items.Count * grid.RowHeight + grid.ColumnHeaderHeight + 2 > gridHeight;
            verticalScroll.Add(needsScroll);
            naturalWidths.Add(widths);
            var desired = widths.Sum() + 2 + (needsScroll ? scrollbar : 0) + 1;
            maxDesired = Math.Max(maxDesired, desired);
        }

        var available = ContentHost.ActualWidth - 26;
        if (double.IsNaN(available) || available < 200) available = 700;
        var commonWidth = Math.Max(200, Math.Ceiling(Math.Min(maxDesired, available)));

        for (var g = 0; g < grids.Length; g++)
        {
            var grid = grids[g];
            var widths = naturalWidths[g];
            var inner = commonWidth - 2 - (verticalScroll[g] ? scrollbar : 0) - 1;
            var used = widths.Sum();
            if (widths.Length > 0 && inner > used) widths[^1] += inner - used;
            for (var i = 0; i < grid.Columns.Count; i++)
                grid.Columns[i].Width = new DataGridLength(Math.Max(20, Math.Floor(widths[i])));
            grid.Width = commonWidth;
            grid.HorizontalAlignment = HorizontalAlignment.Left;
        }
    }
}
