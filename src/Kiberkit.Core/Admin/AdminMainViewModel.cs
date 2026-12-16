using System.Collections.ObjectModel;
using System.Text.Json;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Json;
using Kiberkit.Core.Mvvm;
using Kiberkit.Core.Update;

namespace Kiberkit.Core.Admin;

public sealed record AdminReportRow(string Time, string Client, string Kind, string Version, string Url, string Result)
{
    public string Summary => $"{Kind} · {Time}\n{Url}" + (string.IsNullOrWhiteSpace(Result) ? string.Empty : "\n" + Result);
}

public sealed record AdminCheckRow(string Url, string Route, int Code, double Time, string Result)
{
    public string Summary => $"{Route} · HTTP {Code} · {Time:0.000}s\n{Result}";
}

public interface IAdminTokenStore
{
    Task<string> GetAsync(string serverId);
    Task SetAsync(string serverId, string token);
    Task RemoveAsync(string serverId);
}

public sealed class NullAdminTokenStore : IAdminTokenStore
{
    public Task<string> GetAsync(string serverId) => Task.FromResult(string.Empty);
    public Task SetAsync(string serverId, string token) => Task.CompletedTask;
    public Task RemoveAsync(string serverId) => Task.CompletedTask;
}

public sealed class AdminViewModelOptions
{
    public required ServerRegistryStore RegistryStore { get; init; }
    public AdminSettings LegacySettings { get; init; } = new();
    public required Func<ServerProfile, Task<IAdminServerClient>> ClientFactory { get; init; }
    public Func<ServerProfile, IServerDeployment?>? DeploymentFactory { get; init; }
    public IAdminTokenStore? TokenStore { get; init; }
    public Func<string, bool>? Confirm { get; init; }
    public Func<string, Task<bool>>? ConfirmAsync { get; init; }
    public Func<Uri, Task<AdminReportProbes?>>? ProbeFactory { get; init; }
    public Func<string, string, Task<string>>? LocalRuleApplier { get; init; }
    public Func<CancellationToken, Task<string>>? ServerPackageDownloader { get; init; }
    public HttpClient? HttpClient { get; init; }
    public string ServerUpdateBaseUrl { get; init; } = "https://kiberkit.duckdns.org/updates/server";
    public string AdminVersion { get; init; } = string.Empty;
}

public sealed class AdminMainViewModel : ObservableObject
{
    private readonly AdminViewModelOptions _options;
    private readonly IAdminTokenStore _tokens;
    private IAdminServerClient? _client;
    private string _clientServerId = string.Empty;
    private bool _initialized;
    private bool _busy;
    private bool _suppressSelection;

    private ServerProfile? _selectedServer;
    private ServerProfile? _moveTargetServer;
    private AdminRequestItem? _selectedRequest;
    private AdminClientItem? _selectedClient;
    private AdminReportItem? _selectedReport;

    private string _editName = string.Empty;
    private string _editHost = string.Empty;
    private string _editSshUser = "root";
    private string _editSshPort = "22";
    private string _editSshKeyPath = string.Empty;
    private string _editRemoteDir = "/opt/kiberkit-control";
    private string _editControlUrl = "https://kiberkit.duckdns.org";
    private string _editDescription = string.Empty;
    private string _editAdminToken = string.Empty;

    private bool _isWriteEnabled;
    private string _statusLine = "готово";
    private string _serverStatusText = "проверка...";
    private bool _serverReachable;
    private string _serverDetails = string.Empty;
    private string _autoApproveText = "Автоодобрение: —";
    private bool _autoApproveActive;
    private string _serversStatus = string.Empty;
    private string _deployStatus = "не выполнялось";
    private string _sshStatus = "не проверялось";
    private string _requestsStatus = "control API";
    private string _clientsStatus = "control API";
    private string _reportsCountText = string.Empty;
    private string _slotInput = string.Empty;
    private string _selectedReportDetail = string.Empty;
    private string _checkUrl = string.Empty;
    private string _checkStatus = "введите URL";
    private string _lastMoveSummary = string.Empty;
    private string _lastMoveProfile = string.Empty;
    private string _lastMoveToken = string.Empty;
    private string _lastMoveTargetInfo = string.Empty;
    private string _lastMovePackagePath = string.Empty;

    public AdminMainViewModel(AdminViewModelOptions options)
    {
        _options = options ?? throw new ArgumentNullException(nameof(options));
        _tokens = options.TokenStore ?? new NullAdminTokenStore();
        AdminVersionText = string.IsNullOrWhiteSpace(options.AdminVersion) ? "версия —" : "версия " + options.AdminVersion;
        WriteStateText = "выкл";

        RefreshCommand = new AsyncRelayCommand(() => RefreshAsync());
        AddServerCommand = new AsyncRelayCommand(AddServerAsync);
        UpdateServerCommand = new AsyncRelayCommand(UpdateServerAsync);
        DeleteServerCommand = new AsyncRelayCommand(DeleteServerAsync, () => Servers.Count > 1);
        TestSshCommand = new AsyncRelayCommand(TestSshAsync, () => SelectedServer is not null && _options.DeploymentFactory is not null);
        DeployServerCommand = new AsyncRelayCommand(DeployServerAsync, () => SelectedServer is not null && _options.DeploymentFactory is not null && !_busy);
        ApproveCommand = new AsyncRelayCommand(ApproveAsync, () => CanWrite && SelectedRequest?.Status == "pending");
        RejectCommand = new AsyncRelayCommand(RejectAsync, () => CanWrite && SelectedRequest?.Status == "pending");
        ReprofileCommand = new AsyncRelayCommand(ReprofileAsync, () => CanWrite && SelectedRequest?.Status == "approved");
        RevokeCommand = new AsyncRelayCommand(RevokeAsync, () => CanWrite && SelectedClient?.Status == "active");
        MoveClientCommand = new AsyncRelayCommand(MoveClientAsync, () => CanWrite && SelectedClient?.Status == "active" && MoveTargetServer is not null && !string.Equals(MoveTargetServer.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));
        CheckLinkCommand = new AsyncRelayCommand(CheckLinkAsync);
        CopyTransferInfoCommand = new RelayCommand(() => { if (!string.IsNullOrEmpty(LastMoveSummary)) StatusLine = LastMoveSummary; });
        ApproveItemCommand = new AsyncRelayCommand<AdminRequestItem>(async item => { SelectedRequest = item; await ApproveAsync(); }, item => _isWriteEnabled && item.Status == "pending");
        RejectItemCommand = new AsyncRelayCommand<AdminRequestItem>(async item => { SelectedRequest = item; await RejectAsync(); }, item => _isWriteEnabled && item.Status == "pending");
        RevokeItemCommand = new AsyncRelayCommand<AdminClientItem>(async item => { SelectedClient = item; await RevokeAsync(); }, item => _isWriteEnabled && item.Status == "active");
        MoveItemCommand = new AsyncRelayCommand<AdminClientItem>(async item => { SelectedClient = item; await MoveClientAsync(); }, item => CanWrite && item.Status == "active" && MoveTargetServer is not null && !string.Equals(MoveTargetServer.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));

        var active = _options.RegistryStore.Load(_options.LegacySettings);
        foreach (var profile in active.Servers)
            Servers.Add(profile);
        _suppressSelection = true;
        SelectedServer = Servers.FirstOrDefault(s => s.Id == active.ActiveServerId) ?? Servers.FirstOrDefault();
        MoveTargetServer = Servers.FirstOrDefault(s => !string.Equals(s.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));
        _suppressSelection = false;
        ApplySelectedServerToEditor();
    }

    public ObservableCollection<ServerProfile> Servers { get; } = [];
    public ObservableCollection<AdminRequestItem> Requests { get; } = [];
    public ObservableCollection<AdminClientItem> Clients { get; } = [];
    public ObservableCollection<AdminReportRow> Reports { get; } = [];
    public ObservableCollection<AdminCheckRow> Checks { get; } = [];

    public AsyncRelayCommand RefreshCommand { get; }
    public AsyncRelayCommand AddServerCommand { get; }
    public AsyncRelayCommand UpdateServerCommand { get; }
    public AsyncRelayCommand DeleteServerCommand { get; }
    public AsyncRelayCommand TestSshCommand { get; }
    public AsyncRelayCommand DeployServerCommand { get; }
    public AsyncRelayCommand ApproveCommand { get; }
    public AsyncRelayCommand RejectCommand { get; }
    public AsyncRelayCommand ReprofileCommand { get; }
    public AsyncRelayCommand RevokeCommand { get; }
    public AsyncRelayCommand MoveClientCommand { get; }
    public AsyncRelayCommand CheckLinkCommand { get; }
    public RelayCommand CopyTransferInfoCommand { get; }
    public AsyncRelayCommand<AdminRequestItem> ApproveItemCommand { get; }
    public AsyncRelayCommand<AdminRequestItem> RejectItemCommand { get; }
    public AsyncRelayCommand<AdminClientItem> RevokeItemCommand { get; }
    public AsyncRelayCommand<AdminClientItem> MoveItemCommand { get; }

    public string AdminVersionText { get; }
    public string RailHostText => SelectedServer is null ? string.Empty : $"{SelectedServer.SshUser}@{SelectedServer.Host}";
    public bool IsBusy => _busy;
    public bool HasDeploymentSupport => _options.DeploymentFactory is not null;

    public ServerProfile? SelectedServer
    {
        get => _selectedServer;
        set
        {
            if (!SetProperty(ref _selectedServer, value)) return;
            OnPropertyChanged(nameof(CanMoveClient));
            OnPropertyChanged(nameof(RailHostText));
            if (_suppressSelection) return;
            _ = SelectServerChangedAsync();
        }
    }

    public ServerProfile? MoveTargetServer
    {
        get => _moveTargetServer;
        set { if (SetProperty(ref _moveTargetServer, value)) MoveClientCommand.RaiseCanExecuteChanged(); }
    }

    public AdminRequestItem? SelectedRequest
    {
        get => _selectedRequest;
        set
        {
            if (!SetProperty(ref _selectedRequest, value)) return;
            ApproveCommand.RaiseCanExecuteChanged();
            RejectCommand.RaiseCanExecuteChanged();
            ReprofileCommand.RaiseCanExecuteChanged();
        }
    }

    public AdminClientItem? SelectedClient
    {
        get => _selectedClient;
        set
        {
            if (!SetProperty(ref _selectedClient, value)) return;
            RevokeCommand.RaiseCanExecuteChanged();
            MoveClientCommand.RaiseCanExecuteChanged();
        }
    }

    public AdminReportItem? SelectedReport
    {
        get => _selectedReport;
        set
        {
            if (!SetProperty(ref _selectedReport, value)) return;
            SelectedReportDetail = value is null ? string.Empty : ReportText(value);
        }
    }

    public bool IsWriteEnabled
    {
        get => _isWriteEnabled;
        set
        {
            if (!SetProperty(ref _isWriteEnabled, value)) return;
            WriteStateText = value ? "вкл" : "выкл";
            OnPropertyChanged(nameof(WriteStateText));
            RaiseActionCommands();
        }
    }

    public string WriteStateText { get; private set; }
    public bool CanWrite => _isWriteEnabled;
    public bool CanMoveClient => SelectedClient?.Status == "active" && MoveTargetServer is not null && !string.Equals(MoveTargetServer.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase);

    public string StatusLine { get => _statusLine; set => SetProperty(ref _statusLine, value); }
    public string ServerStatusText { get => _serverStatusText; set => SetProperty(ref _serverStatusText, value); }
    public bool ServerReachable { get => _serverReachable; set => SetProperty(ref _serverReachable, value); }
    public string ServerDetails { get => _serverDetails; set => SetProperty(ref _serverDetails, value); }
    public string AutoApproveText { get => _autoApproveText; set => SetProperty(ref _autoApproveText, value); }
    public bool AutoApproveActive { get => _autoApproveActive; set => SetProperty(ref _autoApproveActive, value); }
    public string ServersStatus { get => _serversStatus; set => SetProperty(ref _serversStatus, value); }
    public string DeployStatus { get => _deployStatus; set => SetProperty(ref _deployStatus, value); }
    public string SshStatus { get => _sshStatus; set => SetProperty(ref _sshStatus, value); }
    public string RequestsStatus { get => _requestsStatus; set => SetProperty(ref _requestsStatus, value); }
    public string ClientsStatus { get => _clientsStatus; set => SetProperty(ref _clientsStatus, value); }
    public string ReportsCountText { get => _reportsCountText; set => SetProperty(ref _reportsCountText, value); }
    public string SlotInput { get => _slotInput; set => SetProperty(ref _slotInput, value); }
    public string SelectedReportDetail { get => _selectedReportDetail; set => SetProperty(ref _selectedReportDetail, value); }
    public string CheckUrl { get => _checkUrl; set => SetProperty(ref _checkUrl, value); }
    public string CheckStatus { get => _checkStatus; set => SetProperty(ref _checkStatus, value); }
    public string LastMoveSummary { get => _lastMoveSummary; set => SetProperty(ref _lastMoveSummary, value); }
    public string LastMoveProfile { get => _lastMoveProfile; set => SetProperty(ref _lastMoveProfile, value); }
    public string LastMoveToken { get => _lastMoveToken; set => SetProperty(ref _lastMoveToken, value); }
    public string LastMoveTargetInfo { get => _lastMoveTargetInfo; set => SetProperty(ref _lastMoveTargetInfo, value); }
    public string LastMovePackagePath { get => _lastMovePackagePath; set => SetProperty(ref _lastMovePackagePath, value); }

    public string EditName { get => _editName; set => SetProperty(ref _editName, value); }
    public string EditHost { get => _editHost; set => SetProperty(ref _editHost, value); }
    public string EditSshUser { get => _editSshUser; set => SetProperty(ref _editSshUser, value); }
    public string EditSshPort { get => _editSshPort; set => SetProperty(ref _editSshPort, value); }
    public string EditSshKeyPath { get => _editSshKeyPath; set => SetProperty(ref _editSshKeyPath, value); }
    public string EditRemoteDir { get => _editRemoteDir; set => SetProperty(ref _editRemoteDir, value); }
    public string EditControlUrl { get => _editControlUrl; set => SetProperty(ref _editControlUrl, value); }
    public string EditDescription { get => _editDescription; set => SetProperty(ref _editDescription, value); }
    public string EditAdminToken { get => _editAdminToken; set => SetProperty(ref _editAdminToken, value); }

    public async Task InitializeAsync(CancellationToken ct = default)
    {
        _initialized = true;
        await LoadEditorTokenAsync(SelectedServer, ct);
        await RefreshAsync(ct);
    }

    private void ApplySelectedServerToEditor()
    {
        var server = SelectedServer;
        EditName = server?.Name ?? string.Empty;
        EditHost = server?.Host ?? string.Empty;
        EditSshUser = server?.SshUser ?? "root";
        EditSshPort = (server?.SshPort ?? 22).ToString();
        EditSshKeyPath = server?.SshKeyPath ?? string.Empty;
        EditRemoteDir = server?.RemoteDir ?? "/opt/kiberkit-control";
        EditControlUrl = server?.ControlUrl ?? "https://kiberkit.duckdns.org";
        EditDescription = server?.Description ?? string.Empty;
        EditAdminToken = string.Empty;
    }

    private async Task LoadEditorTokenAsync(ServerProfile? server, CancellationToken ct)
    {
        if (server is null) { EditAdminToken = string.Empty; return; }
        try { EditAdminToken = await _tokens.GetAsync(server.Id); }
        catch (Exception) { EditAdminToken = string.Empty; }
    }

    private void NormalizeMoveTarget()
    {
        if (MoveTargetServer is null ||
            string.Equals(MoveTargetServer.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase))
        {
            MoveTargetServer = Servers.FirstOrDefault(s => !string.Equals(s.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));
        }
    }

    private async Task SelectServerChangedAsync()
    {
        ApplySelectedServerToEditor();
        NormalizeMoveTarget();
        await LoadEditorTokenAsync(SelectedServer, default);
        if (!_initialized) return;
        SaveDocument();
        await RefreshAsync();
    }

    private void SaveDocument()
    {
        var doc = new ServersDocument
        {
            ActiveServerId = SelectedServer?.Id ?? string.Empty,
            Servers = Servers.ToList(),
        };
        try { _options.RegistryStore.Save(doc); }
        catch (Exception ex) { StatusLine = "ошибка сохранения серверов: " + ex.Message; }
    }

    private bool TryReadEditor(out ServerProfile profile)
    {
        profile = new ServerProfile();
        var name = EditName.Trim();
        var host = EditHost.Trim();
        if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(host))
        {
            StatusLine = "нужны имя сервера и хост";
            return false;
        }
        if (!int.TryParse(EditSshPort.Trim(), out var port) || port is < 1 or > 65535)
        {
            StatusLine = "неверный SSH-порт";
            return false;
        }
        profile = ServerProfile.Normalize(new ServerProfile
        {
            Id = SelectedServer?.Id ?? Guid.NewGuid().ToString("N")[..12],
            Name = name,
            Host = host,
            SshPort = port,
            SshUser = EditSshUser,
            SshKeyPath = EditSshKeyPath,
            RemoteDir = EditRemoteDir,
            ControlUrl = EditControlUrl,
            Description = EditDescription,
        });
        return true;
    }

    private bool Confirm(string message) => _options.Confirm?.Invoke(message) ?? true;
    private Task<bool> ConfirmAsync(string message) =>
        _options.ConfirmAsync is not null ? _options.ConfirmAsync(message) : Task.FromResult(_options.Confirm?.Invoke(message) ?? true);

    private async Task AddServerAsync()
    {
        if (!TryReadEditor(out var profile)) return;
        if (Servers.Any(s => string.Equals(s.Id, profile.Id, StringComparison.OrdinalIgnoreCase)))
            profile.Id = Guid.NewGuid().ToString("N")[..12];
        if (Servers.Any(s => string.Equals(s.Host, profile.Host, StringComparison.OrdinalIgnoreCase) && string.Equals(s.Name, profile.Name, StringComparison.OrdinalIgnoreCase)))
        {
            StatusLine = "такой сервер уже есть";
            return;
        }
        Servers.Add(profile);
        _suppressSelection = true;
        SelectedServer = profile;
        _suppressSelection = false;
        ApplySelectedServerToEditor();
        NormalizeMoveTarget();
        if (!string.IsNullOrWhiteSpace(EditAdminToken))
            await _tokens.SetAsync(profile.Id, EditAdminToken.Trim());
        SaveDocument();
        DeleteServerCommand.RaiseCanExecuteChanged();
        ServersStatus = $"серверов: {Servers.Count}";
        StatusLine = "сервер добавлен: " + profile.Name;
        if (_initialized) await RefreshAsync();
    }

    private async Task UpdateServerAsync()
    {
        if (SelectedServer is null || !TryReadEditor(out var edited)) return;
        var oldId = SelectedServer.Id;
        edited.Id = oldId;
        var index = Servers.IndexOf(SelectedServer);
        if (index < 0) return;
        Servers[index] = edited;
        if (!string.IsNullOrWhiteSpace(EditAdminToken))
            await _tokens.SetAsync(oldId, EditAdminToken.Trim());
        else
            await _tokens.RemoveAsync(oldId);
        _client = null;
        _clientServerId = string.Empty;
        _suppressSelection = true;
        SelectedServer = edited;
        _suppressSelection = false;
        SaveDocument();
        StatusLine = "сервер сохранён: " + edited.Name;
        if (_initialized) await RefreshAsync();
    }

    private async Task DeleteServerAsync()
    {
        if (SelectedServer is null || Servers.Count <= 1) return;
        var target = SelectedServer;
        if (!await ConfirmAsync($"Удалить сервер {target.Name} ({target.Host}) из списка?")) return;
        Servers.Remove(target);
        await _tokens.RemoveAsync(target.Id);
        _suppressSelection = true;
        SelectedServer = Servers[0];
        NormalizeMoveTarget();
        _suppressSelection = false;
        ApplySelectedServerToEditor();
        _client = null;
        _clientServerId = string.Empty;
        SaveDocument();
        DeleteServerCommand.RaiseCanExecuteChanged();
        StatusLine = "сервер удалён: " + target.Name;
        await RefreshAsync();
    }

    private async Task TestSshAsync()
    {
        var server = SelectedServer;
        if (server is null) return;
        var deploy = _options.DeploymentFactory?.Invoke(server);
        if (deploy is null) { SshStatus = "SSH-деплой доступен только в Windows-админке"; DeployStatus = SshStatus; return; }
        SshStatus = "проверка SSH...";
        try
        {
            var info = await deploy.TestConnectionAsync();
            if (!info.Reachable)
            {
                SshStatus = "SSH ошибка: " + info.Error;
                return;
            }
            SshStatus = $"{info.Hostname} · {info.Python} · docker: {(string.IsNullOrWhiteSpace(info.Docker) ? "нет" : "есть")} · caddy: {(string.IsNullOrWhiteSpace(info.Caddy) ? "нет" : "есть")} · control: {info.ControlActive} {info.Version}";
            StatusLine = "SSH OK: " + server.Name;
        }
        catch (Exception ex)
        {
            SshStatus = "SSH ошибка: " + ex.Message;
        }
    }

    private async Task DeployServerAsync()
    {
        var server = SelectedServer;
        if (server is null) return;
        var deploy = _options.DeploymentFactory?.Invoke(server);
        if (deploy is null) { DeployStatus = "установка/обновление по SSH доступны только в Windows-админке"; return; }
        if (!await ConfirmAsync($"{(server.Name)}: установить/обновить Киберкит Сервер по SSH на {server.Host}?\nДанные, config.json и admin.token сохраняются; правила шаблона объединяются.")) return;
        DeployStatus = "проверка SSH...";
        try
        {
            var info = await deploy.TestConnectionAsync();
            if (!info.Reachable) { DeployStatus = "SSH недоступен: " + info.Error; return; }
            DeployStatus = "загрузка пакета сервера...";
            var zip = await DownloadServerPackageAsync(default);
            var update = info.HasConfig || string.Equals(info.ControlActive, "active", StringComparison.OrdinalIgnoreCase);
            DeployStatus = update ? "обновление сервера и компонентов..." : "установка сервера...";
            var result = await deploy.DeployAsync(zip, server.ControlUrl, update);
            DeployStatus = "готово: " + result.Output.Replace("\n", " | ");
            StatusLine = "сервер " + (update ? "обновлён" : "установлен") + ": " + server.Name;
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            DeployStatus = "ошибка: " + ex.Message;
            StatusLine = DeployStatus;
        }
    }

    private async Task<string> DownloadServerPackageAsync(CancellationToken ct)
    {
        if (_options.ServerPackageDownloader is not null)
        {
            ct.ThrowIfCancellationRequested();
            return await _options.ServerPackageDownloader(ct);
        }
        var http = _options.HttpClient ?? new HttpClient { Timeout = TimeSpan.FromSeconds(90) };
        try
        {
            var update = UpdateService.FromServer(http, _options.ServerUpdateBaseUrl);
            var manifest = await update.FetchManifestAsync(ct);
            var path = Path.Combine(Path.GetTempPath(), $"kiberkit-server-{manifest.Version}.zip");
            return await update.DownloadAsync(manifest, path, null, ct);
        }
        finally
        {
            if (_options.HttpClient is null) http.Dispose();
        }
    }

    private async Task EnsureClientAsync(CancellationToken ct)
    {
        var server = SelectedServer ?? throw new AdminControlException("сервер не выбран");
        if (_client is not null && string.Equals(_clientServerId, server.Id, StringComparison.OrdinalIgnoreCase)) return;
        _client = await _options.ClientFactory(server);
        _clientServerId = server.Id;
    }

    public async Task RefreshAsync(CancellationToken ct = default)
    {
        if (_busy) return;
        if (SelectedServer is null)
        {
            ServerStatusText = "сервер не выбран";
            ServerReachable = false;
            return;
        }
        _busy = true;
        RaiseBusyCommands();
        var errors = new List<string>();
        try
        {
            IAdminServerClient client;
            try { await EnsureClientAsync(ct); client = _client!; }
            catch (Exception ex)
            {
                ServerStatusText = "нет подключения";
                ServerReachable = false;
                ServerDetails = ex.Message;
                StatusLine = "error: " + ex.Message;
                errors.Add(ex.Message);
                return;
            }
            await RefreshCoreAsync(client, errors, ct);
        }
        finally
        {
            _busy = false;
            RaiseBusyCommands();
            UpdateActionStates();
        }
    }

    private async Task RefreshCoreAsync(IAdminServerClient client, List<string> errors, CancellationToken ct)
    {
        var stopwatch = System.Diagnostics.Stopwatch.StartNew();
        var statusTask = TryAsync(() => client.GetStatusAsync(ct), "server", errors);
        var requestsTask = TryAsync(() => client.GetRequestsAsync(ct), "requests", errors);
        var clientsTask = TryAsync(() => client.GetClientsAsync(ct), "clients", errors);
        var reportsTask = TryAsync(() => client.GetReportsAsync(ct), "reports", errors);
        await Task.WhenAll(statusTask, requestsTask, clientsTask, reportsTask);

        ApplyServer(statusTask.Result);

        var selectedRequestId = SelectedRequest?.Id;
        var selectedClientId = SelectedClient?.Id;
        Requests.Clear();
        foreach (var item in requestsTask.Result ?? []) Requests.Add(item);
        Clients.Clear();
        foreach (var item in clientsTask.Result ?? []) Clients.Add(item);
        Reports.Clear();
        foreach (var item in reportsTask.Result ?? []) Reports.Add(MapReport(item));
        SelectedRequest = Requests.FirstOrDefault(r => r.Id == selectedRequestId);
        SelectedClient = Clients.FirstOrDefault(c => c.Id == selectedClientId);

        RequestsStatus = requestsTask.Result is null ? "control API: error" : $"control API: {Requests.Count} заявок";
        ClientsStatus = clientsTask.Result is null ? "control API: error" : $"control API: {Clients.Count} клиентов";
        ReportsCountText = Reports.Count.ToString();
        ServersStatus = $"серверов: {Servers.Count}";
        StatusLine = errors.Count == 0
            ? $"ok  {DateTime.Now:HH:mm:ss}  {stopwatch.ElapsedMilliseconds} ms"
            : "error: " + string.Join("  |  ", errors);
    }

    private static async Task<T?> TryAsync<T>(Func<Task<T>> action, string name, List<string> errors)
    {
        try { return await action(); }
        catch (Exception ex)
        {
            lock (errors) errors.Add($"{name}: {ex.Message}");
            return default;
        }
    }

    private void ApplyServer(AdminServerStatus? status)
    {
        if (status is null)
        {
            ServerStatusText = "НЕДОСТУПЕН";
            ServerReachable = false;
            AutoApproveText = "Автоодобрение: —";
            AutoApproveActive = false;
            ServerDetails = SelectedServer is null ? string.Empty : SelectedServer.Host;
            return;
        }
        ServerStatusText = status.Ok ? "ДОСТУПЕН" : "НЕДОСТУПЕН";
        ServerReachable = status.Ok;
        AutoApproveText = status.AutoApprove
            ? "Автоодобрение: ВКЛ до " + status.AutoApproveUntil
            : "Автоодобрение: выкл";
        AutoApproveActive = status.AutoApprove;
        ServerDetails =
            $"{status.Container}\npeers: {status.Peers}\n{status.Awg}\n{status.Go}\n" +
            $"версия: {(string.IsNullOrWhiteSpace(status.Version) ? "-" : status.Version)} · правил: {status.ProfileRules}" +
            (string.IsNullOrWhiteSpace(status.PublicUrl) ? string.Empty : "\n" + status.PublicUrl);
    }

    private static AdminReportRow MapReport(AdminReportItem item)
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
        return new AdminReportRow(item.Created ?? string.Empty, item.ClientId ?? item.RequestId ?? string.Empty, kind, version, url, result);
    }

    private static string? ReadString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    private static string ReportText(AdminReportItem item)
    {
        var row = MapReport(item);
        return $"{row.Time}  {row.Client}  [{row.Kind}]  {row.Version}  {row.Url}  {row.Result}";
    }

    private async Task ApproveAsync()
    {
        if (!EnsureWrite() || SelectedRequest is not { Status: "pending" } request) { StatusLine = "выберите заявку"; return; }
        int? slot = null;
        var slotText = SlotInput.Trim();
        if (slotText.Length > 0)
        {
            if (!int.TryParse(slotText, out var parsed) || parsed < 1) { StatusLine = "слот должен быть положительным числом"; return; }
            slot = parsed;
        }
        if (!await ConfirmAsync($"Одобрить {request.Name}?\nслот: {(slot?.ToString() ?? "авто")}")) return;
        await RunActionAsync(async ct =>
        {
            await EnsureClientAsync(ct);
            var r = await _client!.ApproveAsync(request.Id, slot, ct);
            return r.Slot is null ? $"одобрено: {request.Name}" : $"одобрено: {request.Name}  slot={r.Slot}";
        });
    }

    private async Task RejectAsync()
    {
        if (!EnsureWrite() || SelectedRequest is not { Status: "pending" } request) { StatusLine = "выберите заявку"; return; }
        if (!await ConfirmAsync($"Отклонить заявку {request.Name}?")) return;
        await RunActionAsync(async ct =>
        {
            await EnsureClientAsync(ct);
            await _client!.RejectAsync(request.Id, ct);
            return $"отклонено: {request.Name}";
        });
    }

    private async Task ReprofileAsync()
    {
        if (!EnsureWrite() || SelectedRequest is not { Status: "approved" } request) { StatusLine = "заявка не одобрена"; return; }
        if (!await ConfirmAsync($"Перевыпустить профиль для {request.Name}?\n{request.Ip}")) return;
        await RunActionAsync(async ct =>
        {
            await EnsureClientAsync(ct);
            await _client!.ReprofileAsync(request.Id, ct);
            return $"профиль перевыпущен: {request.Name}";
        });
    }

    private async Task RevokeAsync()
    {
        if (!EnsureWrite() || SelectedClient is not { Status: "active" } selected) { StatusLine = "выберите клиента"; return; }
        if (!await ConfirmAsync($"Отозвать клиента {selected.Name}?\n{selected.Ip}")) return;
        await RunActionAsync(async ct =>
        {
            await EnsureClientAsync(ct);
            await _client!.RevokeClientAsync(selected.Id, ct);
            return $"отозван: {selected.Name}";
        });
    }

    private bool EnsureWrite()
    {
        if (_isWriteEnabled) return true;
        StatusLine = "включите «Разрешить изменения»";
        return false;
    }

    private async Task RunActionAsync(Func<CancellationToken, Task<string>> action, CancellationToken ct = default)
    {
        if (_busy) return;
        _busy = true;
        RaiseBusyCommands();
        try
        {
            StatusLine = await action(ct);
            if (!ct.IsCancellationRequested)
            {
                _busy = false;
                await RefreshAsync(ct);
            }
        }
        catch (Exception ex)
        {
            StatusLine = "error: " + ex.Message;
        }
        finally
        {
            _busy = false;
            RaiseBusyCommands();
            UpdateActionStates();
        }
    }

    private void RaiseBusyCommands()
    {
        OnPropertyChanged(nameof(IsBusy));
        RefreshCommand.RaiseCanExecuteChanged();
        DeployServerCommand.RaiseCanExecuteChanged();
        ApproveCommand.RaiseCanExecuteChanged();
        RejectCommand.RaiseCanExecuteChanged();
        ReprofileCommand.RaiseCanExecuteChanged();
        RevokeCommand.RaiseCanExecuteChanged();
        MoveClientCommand.RaiseCanExecuteChanged();
        CheckLinkCommand.RaiseCanExecuteChanged();
        ApproveItemCommand.RaiseCanExecuteChanged();
        RejectItemCommand.RaiseCanExecuteChanged();
        RevokeItemCommand.RaiseCanExecuteChanged();
        MoveItemCommand.RaiseCanExecuteChanged();
    }

    private void UpdateActionStates()
    {
        ApproveCommand.RaiseCanExecuteChanged();
        RejectCommand.RaiseCanExecuteChanged();
        ReprofileCommand.RaiseCanExecuteChanged();
        RevokeCommand.RaiseCanExecuteChanged();
        MoveClientCommand.RaiseCanExecuteChanged();
        TestSshCommand.RaiseCanExecuteChanged();
        DeployServerCommand.RaiseCanExecuteChanged();
        DeleteServerCommand.RaiseCanExecuteChanged();
        ApproveItemCommand.RaiseCanExecuteChanged();
        RejectItemCommand.RaiseCanExecuteChanged();
        RevokeItemCommand.RaiseCanExecuteChanged();
        MoveItemCommand.RaiseCanExecuteChanged();
    }

    private void RaiseActionCommands() => UpdateActionStates();

    public async Task MoveClientAsync()
    {
        if (!EnsureWrite() || SelectedClient is not { Status: "active" } client) { StatusLine = "выберите активного клиента"; return; }
        var sourceServer = SelectedServer;
        var targetServer = MoveTargetServer;
        if (sourceServer is null || targetServer is null || string.Equals(sourceServer.Id, targetServer.Id, StringComparison.OrdinalIgnoreCase))
        {
            StatusLine = "выберите другой сервер для переноса";
            return;
        }
        if (!await ConfirmAsync($"Перенести клиента {client.Name} ({client.Ip}) с {sourceServer.Name} на {targetServer.Name}?\nНа исходном сервере клиент будет отозван; на целевом получит новый профиль и токен.")) return;

        LastMoveSummary = "перенос...";
        LastMoveProfile = string.Empty;
        LastMoveToken = string.Empty;
        LastMoveTargetInfo = string.Empty;
        LastMovePackagePath = string.Empty;
        try
        {
            await EnsureClientAsync(default);
            var sourceClient = _client!;
            var export = await sourceClient.ExportClientAsync(client.Id);
            var targetClient = await _options.ClientFactory(targetServer);
            var imported = await targetClient.ImportClientAsync(new ClientImportRequest
            {
                Name = export.Name,
                MachineId = export.MachineId,
                PublicKey = export.PublicKey,
            });
            string revokeNote;
            try
            {
                await sourceClient.RevokeClientAsync(client.Id);
                revokeNote = "исходный клиент отозван";
            }
            catch (Exception ex)
            {
                revokeNote = "источник не отозван: " + ex.Message;
            }
            LastMoveTargetInfo = $"{targetServer.Name} · слот {imported.Slot} · {imported.Ip}";
            LastMoveProfile = imported.Profile ?? string.Empty;
            LastMoveToken = imported.DeviceToken ?? string.Empty;
            var packagePath = SaveTransferPackage(export, targetServer, imported);
            LastMovePackagePath = packagePath;
            LastMoveSummary = $"перенесён {export.Name}: {sourceServer.Name} → {targetServer.Name}, слот {imported.Slot}, {imported.Ip}; {revokeNote}" +
                              (packagePath.Length > 0 ? "; пакет: " + packagePath : "; новый профиль и токен получены");
            StatusLine = LastMoveSummary;
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            LastMoveSummary = "ошибка переноса: " + ex.Message;
            StatusLine = LastMoveSummary;
        }
    }

    private string SaveTransferPackage(ClientExport export, ServerProfile target, ClientImportResult imported)
    {
        try
        {
            var baseDir = Path.GetDirectoryName(_options.RegistryStore.FilePath) ?? Path.GetTempPath();
            var dir = Path.Combine(baseDir, "transfers");
            Directory.CreateDirectory(dir);
            var safeName = string.Concat(export.Name.Select(ch => char.IsLetterOrDigit(ch) || ch is '-' or '_' ? ch : '_'));
            var path = Path.Combine(dir, $"{safeName}-{target.Id}-slot{imported.Slot}.json");
            var package = new
            {
                schema = 1,
                name = export.Name,
                machine_id = export.MachineId,
                public_key = export.PublicKey,
                target_server = target.Name,
                control_url = string.IsNullOrWhiteSpace(imported.ControlUrl) ? target.ControlUrl : imported.ControlUrl,
                slot = imported.Slot,
                ip = imported.Ip,
                profile = imported.Profile,
                device_token = imported.DeviceToken,
            };
            File.WriteAllText(path, JsonSerializer.Serialize(package, KkJson.Indented), new System.Text.UTF8Encoding(false));
            return path;
        }
        catch (Exception)
        {
            return string.Empty;
        }
    }

    private async Task CheckLinkAsync()
    {
        // local probes (Windows) may take up to ~8s; VM remains single-flight
        var text = CheckUrl.Trim();
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            CheckStatus = "нужен http(s) URL";
            return;
        }
        if (_busy) return;
        _busy = true;
        RaiseBusyCommands();
        CheckStatus = "проверка...";
        try
        {
            await EnsureClientAsync(default);
            AdminReportProbes? probes = null;
            if (_options.ProbeFactory is not null)
            {
                try { probes = await _options.ProbeFactory(uri); }
                catch (Exception) { probes = null; }
            }
            var result = await _client!.SendReportAsync(text, probes);
            var route = (result.Route ?? string.Empty).ToUpperInvariant();
            var label = RouteLabel(route);
            string ruleNote;
            if (route is "DIRECT" or "VPS" or "WARP" && _options.LocalRuleApplier is not null)
            {
                try { ruleNote = await _options.LocalRuleApplier(text, route); }
                catch (Exception ex) { ruleNote = "локальное правило: error: " + ex.Message; }
            }
            else
            {
                ruleNote = route switch
                {
                    "CURRENT" => "текущий маршрут работает, правило не требуется",
                    "UNREACHABLE" => "рабочий маршрут не найден, правило не добавлено",
                    _ when route is "DIRECT" or "VPS" or "WARP" => "правило на сервере применено",
                    _ => "рабочий маршрут не найден",
                };
            }
            Checks.Insert(0, new AdminCheckRow(text, label, result.Http, result.Time, ruleNote));
            CheckStatus = $"{(string.IsNullOrWhiteSpace(result.Result) ? label : result.Result)}  ·  {ruleNote}  ·  {DateTime.Now:HH:mm:ss}";
            StatusLine = "проверка ссылки: " + label;
            _busy = false;
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            CheckStatus = "error: " + ex.Message;
            StatusLine = "error: " + ex.Message;
        }
        finally
        {
            _busy = false;
            RaiseBusyCommands();
        }
    }

    public static string RouteLabel(string route) => route switch
    {
        "DIRECT" => "НАПРЯМУЮ",
        "VPS" => "VPS",
        "WARP" => "WARP",
        "CURRENT" => "ТЕКУЩИЙ",
        "UNREACHABLE" => "НЕТ ПУТИ",
        _ => route,
    };
}
