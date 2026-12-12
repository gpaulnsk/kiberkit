using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Kiberkit.Core.Admin;

namespace Kiberkit.Admin.Wpf;

public partial class MainWindow : Window
{
    private readonly ObservableCollection<AdminRequestItem> _requests = [];
    private readonly ObservableCollection<AdminClientItem> _clients = [];
    private readonly string _settingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit", "Admin", "settings.json");

    private AdminSettings _settings = new();
    private KkctlClient? _client;

    public MainWindow()
    {
        InitializeComponent();
        RequestsGrid.ItemsSource = _requests;
        ClientsGrid.ItemsSource = _clients;
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        ShowPanel("overview");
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
            RailStatus.Text = $"{_settings.SshUser}@{_settings.VpsHost}";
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

        RefreshButton.IsEnabled = false;
        var stopwatch = Stopwatch.StartNew();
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

            var pending = _requests.Where(r => r.Status == "pending").ToList();
            PendingValue.Text = pending.Count.ToString();
            PendingDetail.Text = pending.Count == 0
                ? "нет ожидающих заявок"
                : string.Join(", ", pending.Select(r => r.Name).Take(4));

            ClientsValue.Text = _clients.Count.ToString();
            ClientsDetail.Text = "control API";

            ReportsValue.Text = (reportsTask.Result?.Count ?? 0).ToString();
            ReportsDetail.Text = "control API";

            RequestsStatus.Text = requestsTask.Result is null ? "control API: error" : $"control API: {_requests.Count} заявок";
            ClientsStatus.Text = clientsTask.Result is null ? "control API: error" : $"control API: {_clients.Count} клиентов";

            StatusLine.Text = errors.Count == 0
                ? $"ok  {DateTime.Now:HH:mm:ss}  {stopwatch.ElapsedMilliseconds} ms"
                : "error: " + string.Join("  |  ", errors);
        }
        finally
        {
            RefreshButton.IsEnabled = true;
        }
    }

    private void ApplyServer(ServerStatus? status)
    {
        if (status is null)
        {
            ServerValue.Text = "ERROR";
            ServerValue.Foreground = ResolveBrush("DangerBrush");
            ServerDetail.Text = "control API недоступен";
            SrvHost.Text = _settings.VpsHost;
            return;
        }

        ServerValue.Text = status.Reachable ? "REACHABLE" : "UNREACHABLE";
        ServerValue.Foreground = ResolveBrush(status.Reachable ? "SuccessBrush" : "DangerBrush");
        ServerDetail.Text = status.Reachable
            ? $"{status.Hostname}  //  {status.Container}\npeers={status.Peers}  {status.Awg}  {status.Go}"
            : (string.IsNullOrWhiteSpace(status.Error) ? "нет ответа по SSH" : status.Error);

        SrvHost.Text = status.Host;
        SrvHostname.Text = string.IsNullOrWhiteSpace(status.Hostname) ? "-" : status.Hostname;
        SrvContainer.Text = string.IsNullOrWhiteSpace(status.Container) ? "-" : status.Container;
        SrvPeers.Text = string.IsNullOrWhiteSpace(status.Peers) ? "-" : status.Peers;
        SrvAwg.Text = string.IsNullOrWhiteSpace(status.Awg) ? "-" : status.Awg;
        SrvGo.Text = string.IsNullOrWhiteSpace(status.Go) ? "-" : status.Go;
    }

    private void Nav_Checked(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded) return;
        ShowPanel((sender as RadioButton)?.Tag as string ?? "overview");
    }

    private void ShowPanel(string key)
    {
        var panels = new (string Key, UIElement Panel, string Title, string Subtitle)[]
        {
            ("overview", OverviewPanel, "ОБЗОР", "control plane // vps"),
            ("requests", RequestsPanel, "ЗАЯВКИ", "enrollment // approve / reject"),
            ("clients", ClientsPanel, "КЛИЕНТЫ", "active peers // control API"),
            ("server", ServerPanel, "СЕРВЕР", "ssh // amneziawg"),
            ("reports", ReportsPanel, "ОТЧЁТЫ", "diagnostics"),
            ("check", CheckPanel, "ПРОВЕРКА", "routes // sites"),
        };

        foreach (var (panelKey, panel, _, _) in panels)
        {
            panel.Visibility = panelKey == key ? Visibility.Visible : Visibility.Collapsed;
        }

        var selected = panels.FirstOrDefault(p => p.Key == key);
        PageTitle.Text = selected.Title ?? "ОБЗОР";
        PageSubtitle.Text = selected.Subtitle ?? string.Empty;
    }

    private Brush ResolveBrush(string key) => (Brush)FindResource(key);
}

