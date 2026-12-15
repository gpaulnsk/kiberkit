using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Windows.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Reflection;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Diagnostics;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Update;
using Kiberkit.Core.Windows.Startup;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;

namespace Kiberkit.Admin.Wpf;

public sealed record ReportRow(string Time, string Client, string Kind, string Version, string Url, string Result);
public sealed record CheckRow(string Url, string Route, int Code, double Time, string Result);

public partial class MainWindow : Window
{
    private readonly ObservableCollection<AdminRequestItem> _requests = [];
    private readonly ObservableCollection<AdminClientItem> _clients = [];
    private readonly ObservableCollection<ReportRow> _reports = [];
    private readonly ObservableCollection<CheckRow> _checks = [];
    private readonly string _settingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit", "Admin", "settings.json");

    private AdminSettings _settings = new();
    private KkctlClient? _client;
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
        AdminVersionText.Text = "версия " + CurrentVersion;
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
        RequestsGrid.ItemsSource = _requests;
        ClientsGrid.ItemsSource = _clients;
        ReportsGrid.ItemsSource = _reports;
        CheckGrid.ItemsSource = _checks;
        foreach (var grid in new[] { RequestsGrid, ClientsGrid, ReportsGrid, CheckGrid })
            foreach (var column in grid.Columns)
                column.Width = DataGridLength.Auto;
        SizeChanged += (_, _) => ScheduleTableLayout();
        Loaded += (_, _) => ScheduleTableLayout();
        Loaded += OnLoaded;
    }

    private static string CurrentVersion =>
        (typeof(MainWindow).Assembly.GetName().Version ?? new Version(0, 0, 0)).ToString(3);

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        ShowPanel("server");
        UpdateActions();
        if (Environment.GetEnvironmentVariable("KK_ADMIN_NO_REFRESH") == "1")
        {
            StatusLine.Text = "screenshot mode";
            return;
        }
        await InitializeAsync();
    }

    private async Task InitializeAsync()
    {
        try
        {
            _settings = new AdminSettingsStore(_settingsPath).Load();
            _client = new KkctlClient(new ProcessCommandRunner(), _settings);
            UpdateActions();
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
    }

    private async void Refresh_Click(object sender, RoutedEventArgs e) => await RefreshAsync();

    private async Task RefreshAsync()
    {
        if (_client is null) return;

        SetRefreshEnabled(false);        var stopwatch = Stopwatch.StartNew();
        var errors = new List<string>();

        async Task<T?> TryAsync<T>(Func<Task<T>> action, string name)
        {
            try
            {
                return await action();
            }
            catch (Exception ex)
            {
                lock (errors) errors.Add($"{name}: {ex.Message}");
                return default;
            }
        }

        try
        {
            var statusTask = TryAsync(() => _client.GetServerStatusAsync(), "server");
            var requestsTask = TryAsync(() => _client.GetRequestsAsync(), "requests");
            var clientsTask = TryAsync(() => _client.GetClientsAsync(), "clients");
            var reportsTask = TryAsync(() => _client.GetReportsAsync(), "reports");
            await Task.WhenAll(statusTask, requestsTask, clientsTask, reportsTask);

            ApplyServer(statusTask.Result);

            _requests.Clear();
            foreach (var request in requestsTask.Result ?? Enumerable.Empty<AdminRequestItem>()) _requests.Add(request);
            _clients.Clear();
            foreach (var client in clientsTask.Result ?? Enumerable.Empty<AdminClientItem>()) _clients.Add(client);
            _reports.Clear();
            foreach (var report in reportsTask.Result ?? Enumerable.Empty<AdminReportItem>()) _reports.Add(MapReport(report));

            RequestsStatus.Text = requestsTask.Result is null ? "control API: error" : $"control API: {_requests.Count} заявок";
            ClientsStatus.Text = clientsTask.Result is null ? "control API: error" : $"control API: {_clients.Count} клиентов";
            ScheduleTableLayout();

            StatusLine.Text = errors.Count == 0
                ? $"ok  {DateTime.Now:HH:mm:ss}  {stopwatch.ElapsedMilliseconds} ms"
                : "error: " + string.Join("  |  ", errors);
        }
        finally
        {
            SetRefreshEnabled(true);
            UpdateActions();
        }
    }

    private void ApplyServer(ServerStatus? status)
    {
        if (status is null)
        {
            SrvStatus.Text = "НЕДОСТУПЕН";
            SrvStatus.Foreground = ResolveBrush("DangerBrush");
            SrvHost.Text = _settings.VpsHost;
            return;
        }

        SrvStatus.Text = status.Reachable ? "ДОСТУПЕН" : "НЕДОСТУПЕН";
        SrvStatus.Foreground = ResolveBrush(status.Reachable ? "SuccessBrush" : "DangerBrush");
        SrvStatus.ToolTip = status.Reachable
            ? $"{status.Hostname}  {status.Container}  peers={status.Peers}  {status.Awg}  {status.Go}"
            : (string.IsNullOrWhiteSpace(status.Error) ? "нет ответа по SSH" : status.Error);

        SrvHost.Text = status.Host;
        SrvHostname.Text = string.IsNullOrWhiteSpace(status.Hostname) ? "-" : status.Hostname;
        SrvContainer.Text = string.IsNullOrWhiteSpace(status.Container) ? "-" : status.Container;
        SrvPeers.Text = string.IsNullOrWhiteSpace(status.Peers) ? "-" : status.Peers;
        SrvAwg.Text = string.IsNullOrWhiteSpace(status.Awg) ? "-" : status.Awg;
        SrvGo.Text = string.IsNullOrWhiteSpace(status.Go) ? "-" : status.Go;
    }

    private static ReportRow MapReport(AdminReportItem item)
    {
        var kind = "v2";
        var version = string.Empty;
        var url = string.Empty;
        var result = string.Empty;

        if (item.Payload is { ValueKind: JsonValueKind.Object } payload)
        {
            kind = ReadString(payload, "kind") ?? kind;
            version = ReadString(payload, "client_version") ?? ReadString(payload, "version") ?? string.Empty;
            url = ReadString(payload, "url") ?? string.Empty;
            if (payload.TryGetProperty("summary", out var summary) && summary.ValueKind == JsonValueKind.Object)
                result = ReadString(summary, "result") ?? string.Empty;
            if (result.Length == 0) result = ReadString(payload, "working_route") ?? ReadString(payload, "degraded") ?? string.Empty;
        }

        return new ReportRow(item.Created ?? string.Empty, item.ClientId ?? item.RequestId ?? string.Empty, kind, version, url, result);
    }

    private static string? ReadString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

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

    public string DescribeGrid()
    {
        var sb = new System.Text.StringBuilder();
        sb.AppendLine($"grid={RequestsGrid.ActualWidth:0}x{RequestsGrid.ActualHeight:0} header={RequestsGrid.ColumnHeaderHeight}");
        foreach (var column in RequestsGrid.Columns)
            sb.AppendLine($"{column.Header}: width={column.Width} actual={column.ActualWidth:0} min={column.MinWidth:0}");
        return sb.ToString();
    }

    private void Nav_Checked(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded) return;
        ShowPanel((sender as RadioButton)?.Tag as string ?? "server");
    }

    private void CardHeader_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string key }) return;
        var map = new Dictionary<string, (FrameworkElement Body, string Title)>
        {
            ["requests"] = (RequestsBody, "ЗАЯВКИ НА РЕГИСТРАЦИЮ"),
            ["clients"] = (ClientsBody, "КЛИЕНТЫ"),
            ["server"] = (ServerBody, "VPS · AMNEZIAWG"),
            ["reports"] = (ReportsBody, "ОТЧЁТЫ"),
            ["check"] = (CheckBody, "ПРОВЕРКА ССЫЛОК"),
            ["adminUpdate"] = (AdminUpdateBody, "ОБНОВЛЕНИЕ"),
            ["adminAutostart"] = (AdminAutostartBody, "АВТОЗАГРУЗКА"),
        };
        if (!map.TryGetValue(key, out var item)) return;

        var open = item.Body.Visibility != Visibility.Visible;
        item.Body.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
        ((Button)sender).Content = (open ? "[-] " : "[+] ") + item.Title;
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
        if (MessageBox.Show(this, $"Обновить Киберкит Админ до {_pendingUpdate.Version}? Приложение перезапустится.",
                "КИБЕРКИТ АДМИН", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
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

    private void SetRefreshEnabled(bool enabled)
    {
        foreach (var button in new[]
                 {
                     ServerRefreshButton, RequestsRefreshButton, ClientsRefreshButton,
                     ReportsRefreshButton, DiagnosticsRefreshButton,
                 })
        {
            button.IsEnabled = enabled;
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

            StatusLine.Text = ChkAdminAutostart.IsChecked == true
                ? "автозапуск Киберкит Админ включён"
                : "автозапуск Киберкит Админ выключен";
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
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
            // Right click opens the menu natively; a single left click must use the
            // same internal path, otherwise the menu is mispositioned and stays open.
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

    private void Write_Changed(object sender, RoutedEventArgs e) => UpdateActions();

    private void RequestsGrid_SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdateActions();

    private void ClientsGrid_SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdateActions();

    private void UpdateActions()
    {
        var write = ChkWrite.IsChecked == true;
        var request = RequestsGrid.SelectedItem as AdminRequestItem;
        var client = ClientsGrid.SelectedItem as AdminClientItem;

        ApproveButton.IsEnabled = write && request?.Status == "pending";
        RejectButton.IsEnabled = write && request?.Status == "pending";
        ReprofileButton.IsEnabled = write && request?.Status == "approved";
        RevokeButton.IsEnabled = write && client?.Status == "active";
        SlotBox.IsReadOnly = !(write && request?.Status == "pending");

        RailStatus.Inlines.Clear();
        RailStatus.Inlines.Add(new Run($"{_settings.SshUser}@{_settings.VpsHost}\nизменения: "));
        RailStatus.Inlines.Add(new Run(write ? "вкл" : "выкл")
        {
            Foreground = ResolveBrush(write ? "SuccessBrush" : "DangerBrush"),
            FontWeight = FontWeights.SemiBold,
        });
    }

    private bool EnsureWrite()
    {
        if (ChkWrite.IsChecked == true) return true;
        StatusLine.Text = "включите «Разрешить изменения»";
        return false;
    }

    private bool Confirm(string message) =>
        MessageBox.Show(this, message, "КИБЕРКИТ АДМИН", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes;

    private async void Approve_Click(object sender, RoutedEventArgs e)
    {
        if (!EnsureWrite()) return;
        if (RequestsGrid.SelectedItem is not AdminRequestItem request) { StatusLine.Text = "выберите заявку"; return; }
        if (request.Status != "pending") { StatusLine.Text = "заявка не в статусе pending"; return; }

        int? slot = null;
        var slotText = SlotBox.Text.Trim();
        if (slotText.Length > 0)
        {
            if (!int.TryParse(slotText, out var parsed) || parsed < 1)
            {
                StatusLine.Text = "слот должен быть положительным числом";
                return;
            }
            slot = parsed;
        }

        if (!Confirm($"Одобрить {request.Name}?\nслот: {(slot?.ToString() ?? "авто")}")) return;
        await RunActionAsync(() => _client!.ApproveAsync(request.Id, slot), $"одобрено: {request.Name}");
    }

    private async void Reject_Click(object sender, RoutedEventArgs e)
    {
        if (!EnsureWrite()) return;
        if (RequestsGrid.SelectedItem is not AdminRequestItem request) { StatusLine.Text = "выберите заявку"; return; }
        if (request.Status != "pending") { StatusLine.Text = "заявка не в статусе pending"; return; }
        if (!Confirm($"Отклонить заявку {request.Name}?")) return;
        await RunActionAsync(() => _client!.RejectAsync(request.Id), $"отклонено: {request.Name}");
    }

    private async void Reprofile_Click(object sender, RoutedEventArgs e)
    {
        if (!EnsureWrite()) return;
        if (RequestsGrid.SelectedItem is not AdminRequestItem request) { StatusLine.Text = "выберите заявку"; return; }
        if (request.Status != "approved") { StatusLine.Text = "заявка не одобрена"; return; }
        if (!Confirm($"Перевыпустить профиль для {request.Name}?\n{request.Ip}")) return;
        await RunActionAsync(() => _client!.ReprofileAsync(request.Id), $"профиль перевыпущен: {request.Name}");
    }

    private async void Revoke_Click(object sender, RoutedEventArgs e)
    {
        if (!EnsureWrite()) return;
        if (ClientsGrid.SelectedItem is not AdminClientItem client) { StatusLine.Text = "выберите клиента"; return; }
        if (client.Status != "active") { StatusLine.Text = "клиент не активен"; return; }
        if (!Confirm($"Отозвать клиента {client.Name}?\n{client.Ip}")) return;
        await RunActionAsync(() => _client!.RevokeClientAsync(client.Id), $"отозван: {client.Name}");
    }

    private async Task RunActionAsync(Func<Task<ControlActionResult>> action, string successText)
    {
        if (_client is null) return;
        try
        {
            var result = await action();
            StatusLine.Text = result.Slot is null ? successText : $"{successText}  slot={result.Slot}";
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
    }

    private async void CheckRun_Click(object sender, RoutedEventArgs e)
    {
        var text = CheckUrl.Text.Trim();
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            CheckStatus.Text = "нужен http(s) URL";
            return;
        }
        if (_client is null)
        {
            CheckStatus.Text = "нет подключения к control API";
            return;
        }

        CheckRunButton.IsEnabled = false;
        CheckStatus.Text = "проверка...";
        try
        {
            var directTask = ProbeLocalAsync(uri, proxyPort: null);
            var proxyTask = ProbeLocalAsync(uri, _settings.ProxyPort);
            var warpTask = ResourceRuleApplier.ProbeViaGroupAsync("WARP", text, 8000);
            await Task.WhenAll(directTask, proxyTask, warpTask);

            var probes = new AdminReportProbes
            {
                Direct = directTask.Result,
                Proxy = proxyTask.Result,
                Warp = warpTask.Result,
            };
            var result = await _client.SendReportAsync(text, probes);
            var route = (result.Route ?? string.Empty).ToUpperInvariant();
            var label = RouteLabel(route);

            var ruleNote = route switch
            {
                "DIRECT" or "VPS" or "WARP" => await ApplyLocalRuleAsync(text, route),
                "CURRENT" => "текущий маршрут работает, правило не требуется",
                _ => "рабочий маршрут не найден, правило не добавлено",
            };

            _checks.Insert(0, new CheckRow(text, label, result.Http, result.Time, ruleNote));
            ScheduleTableLayout();
            var summary = string.IsNullOrWhiteSpace(result.Result) ? label : result.Result;
            CheckStatus.Text = $"{summary}  ·  {ruleNote}  ·  {DateTime.Now:HH:mm:ss}";
            StatusLine.Text = "проверка ссылки: " + label;
        }
        catch (Exception ex)
        {
            CheckStatus.Text = "error: " + ex.Message;
            StatusLine.Text = "error: " + ex.Message;
        }
        finally
        {
            CheckRunButton.IsEnabled = true;
        }
    }

    private async Task<string> ApplyLocalRuleAsync(string url, string route)
    {
        try
        {
            var apply = await new ResourceRuleApplier().ApplyAsync(url, route, _settings);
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

    private static async Task<ProbeResult> ProbeLocalAsync(Uri uri, int? proxyPort)
    {
        using var handler = proxyPort is int port
            ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{port}"), UseProxy = true }
            : new HttpClientHandler { UseProxy = false };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(10) };
        return await HttpProbe.ProbeAsync(client, uri);
    }

    private static string RouteLabel(string route) => route switch
    {
        "DIRECT" => "НАПРЯМУЮ",
        "VPS" => "VPS",
        "WARP" => "WARP",
        "CURRENT" => "ТЕКУЩИЙ",
        "UNREACHABLE" => "НЕТ ПУТИ",
        _ => route,
    };

    private void ReportsGrid_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        ReportDetail.Text = ReportsGrid.SelectedItem is ReportRow row
            ? $"{row.Time}  {row.Client}  [{row.Kind}]  {row.Version}  {row.Url}  {row.Result}"
            : string.Empty;
    }

    private void CheckUrl_Changed(object sender, TextChangedEventArgs e)
    {
        if (CheckUrlHint is null) return;
        CheckUrlHint.Visibility = string.IsNullOrWhiteSpace(CheckUrl.Text)
            ? Visibility.Visible
            : Visibility.Collapsed;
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
                CultureInfo.CurrentCulture,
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
                            try { text = string.Format(CultureInfo.CurrentCulture, format, value); }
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

        var available = ContentHost.ActualWidth - 26; // card padding 12*2 + border 1*2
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

    private System.Windows.Media.Brush ResolveBrush(string key) => (System.Windows.Media.Brush)FindResource(key);
}
