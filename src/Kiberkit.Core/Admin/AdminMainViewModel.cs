using System.Collections.ObjectModel;
using System.Text.Json;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Json;
using Kiberkit.Core.Qr;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Mvvm;
using Kiberkit.Core.Update;

namespace Kiberkit.Core.Admin;

public sealed record AdminReportRow(string Time, string Client, string Kind, string Version, string Url, string Result, string ServerName = "", string ServerId = "")
{
    public string ServerColor => ServerColorPalette.For(ServerId, ServerName);
    public string Summary => (string.IsNullOrWhiteSpace(ServerName) ? string.Empty : ServerName + " · ") + $"{Kind} · {Time}\n{Url}" + (string.IsNullOrWhiteSpace(Result) ? string.Empty : "\n" + Result);
}

public sealed class AdminServerTab : ObservableObject
{
    private bool _isSelected;

    public AdminServerTab(ServerProfile profile)
    {
        Profile = profile ?? throw new ArgumentNullException(nameof(profile));
    }

    public ServerProfile Profile { get; }
    public string Id => Profile.Id;
    public string Name => Profile.Name;
    public string Host => Profile.Host;
    public string ServerColor => ServerColorPalette.For(Profile.Id, Profile.Name);
    public bool IsDraft => Profile.IsDraft;

    public bool IsSelected
    {
        get => _isSelected;
        set
        {
            if (!SetProperty(ref _isSelected, value)) return;
            OnPropertyChanged(nameof(Caption));
        }
    }

    public string Caption =>
        (IsSelected ? "● " : "○ ") + Profile.Name +
        (Profile.IsDraft ? " (новый)" : string.Empty) +
        (string.IsNullOrWhiteSpace(Profile.Host) ? string.Empty : " · " + Profile.Host);

    public void Refresh()
    {
        OnPropertyChanged(nameof(Name));
        OnPropertyChanged(nameof(Host));
        OnPropertyChanged(nameof(ServerColor));
        OnPropertyChanged(nameof(IsDraft));
        OnPropertyChanged(nameof(Caption));
    }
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
    private readonly Dictionary<string, IAdminServerClient> _clients = new(StringComparer.OrdinalIgnoreCase);
    private readonly object _clientsLock = new();
    private bool _initialized;
    private bool _busy;
    private bool _refreshPending;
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
    private string _editTlsPin = string.Empty;
    private string _editDescription = string.Empty;
    private string _tlsStatusText = "TLS: -";
    private string _joinUrl = string.Empty;
    private string _joinWindowsLink = string.Empty;
    private string _joinPin = string.Empty;
    private byte[]? _joinQrPng;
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
        DeleteServerCommand = new AsyncRelayCommand(DeleteServerAsync, () => SelectedServer is not null && (SelectedServer.IsDraft || Servers.Count(s => !s.IsDraft) > 1));
        SelectServerCommand = new RelayCommand<AdminServerTab>(tab => { if (tab is not null) SelectedServer = tab.Profile; });
        TestSshCommand = new AsyncRelayCommand(TestSshAsync, () => SelectedServer is not null && _options.DeploymentFactory is not null);
        DeployServerCommand = new AsyncRelayCommand(DeployServerAsync, () => SelectedServer is not null && _options.DeploymentFactory is not null && !_busy);
        ApproveCommand = new AsyncRelayCommand(ApproveAsync, () => CanWrite && SelectedRequest?.Status == "pending");
        RejectCommand = new AsyncRelayCommand(RejectAsync, () => CanWrite && SelectedRequest?.Status == "pending");
        ReprofileCommand = new AsyncRelayCommand(ReprofileAsync, () => CanWrite && SelectedRequest?.Status == "approved");
        RevokeCommand = new AsyncRelayCommand(RevokeAsync, () => CanWrite && SelectedClient?.Status == "active");
        MoveClientCommand = new AsyncRelayCommand(MoveClientAsync, () => CanMoveClient);
        RotateTlsCommand = new AsyncRelayCommand(RotateTlsAsync, () => CanWrite && SelectedServer is { IsDraft: false } && !_busy);
        AutoApproveCommand = new AsyncRelayCommand(ToggleAutoApproveAsync, () => CanWrite && SelectedServer is { IsDraft: false } && !_busy);
        CheckLinkCommand = new AsyncRelayCommand(CheckLinkAsync);
        CopyTransferInfoCommand = new RelayCommand(() => { if (!string.IsNullOrEmpty(LastMoveSummary)) StatusLine = LastMoveSummary; });
        ApproveItemCommand = new AsyncRelayCommand<AdminRequestItem>(async item => { SelectedRequest = item; await ApproveAsync(); }, item => _isWriteEnabled && item.Status == "pending");
        RejectItemCommand = new AsyncRelayCommand<AdminRequestItem>(async item => { SelectedRequest = item; await RejectAsync(); }, item => _isWriteEnabled && item.Status == "pending");
        RevokeItemCommand = new AsyncRelayCommand<AdminClientItem>(async item => { SelectedClient = item; await RevokeAsync(); }, item => _isWriteEnabled && item.Status == "active");
        MoveItemCommand = new AsyncRelayCommand<AdminClientItem>(async item => { SelectedClient = item; await MoveClientAsync(); }, item => CanWrite && item.Status == "active" && MoveTargetServer is not null && !IsSameServer(MoveTargetServer.Id, ClientServerId(item)));

        var active = _options.RegistryStore.Load(_options.LegacySettings);
        foreach (var profile in active.Servers)
            Servers.Add(profile);
        _suppressSelection = true;
        SelectedServer = Servers.FirstOrDefault(s => s.Id == active.ActiveServerId) ?? Servers.FirstOrDefault();
        MoveTargetServer = Servers.FirstOrDefault(s => !s.IsDraft && !string.Equals(s.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));
        _suppressSelection = false;
        ApplySelectedServerToEditor();
        RebuildServerTabs();
    }

    public ObservableCollection<ServerProfile> Servers { get; } = [];
    public ObservableCollection<AdminServerTab> ServerTabs { get; } = [];
    public ObservableCollection<ServerProfile> ServersForTransfer { get; } = [];
    public ObservableCollection<AdminRequestItem> Requests { get; } = [];
    public ObservableCollection<AdminClientItem> Clients { get; } = [];
    public ObservableCollection<AdminReportRow> Reports { get; } = [];
    public ObservableCollection<AdminCheckRow> Checks { get; } = [];

    public AsyncRelayCommand RefreshCommand { get; }
    public AsyncRelayCommand AddServerCommand { get; }
    public AsyncRelayCommand UpdateServerCommand { get; }
    public AsyncRelayCommand DeleteServerCommand { get; }
    public RelayCommand<AdminServerTab> SelectServerCommand { get; }
    public AsyncRelayCommand TestSshCommand { get; }
    public AsyncRelayCommand DeployServerCommand { get; }
    public AsyncRelayCommand ApproveCommand { get; }
    public AsyncRelayCommand RejectCommand { get; }
    public AsyncRelayCommand ReprofileCommand { get; }
    public AsyncRelayCommand RevokeCommand { get; }
    public AsyncRelayCommand MoveClientCommand { get; }
    public AsyncRelayCommand RotateTlsCommand { get; }
    public AsyncRelayCommand AutoApproveCommand { get; }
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
            UpdateSelectedTab();
            UpdateActionStates();
            if (_suppressSelection) return;
            _ = SelectServerChangedAsync();
        }
    }

    public ServerProfile? MoveTargetServer
    {
        get => _moveTargetServer;
        set
        {
            if (!SetProperty(ref _moveTargetServer, value)) return;
            OnPropertyChanged(nameof(CanMoveClient));
            MoveClientCommand.RaiseCanExecuteChanged();
            MoveItemCommand.RaiseCanExecuteChanged();
        }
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
    public bool CanMoveClient => SelectedClient?.Status == "active" && MoveTargetServer is not null && !IsSameServer(MoveTargetServer.Id, ClientServerId(SelectedClient));

    private string ClientServerId(AdminClientItem? item) =>
        !string.IsNullOrWhiteSpace(item?.ServerId) ? item!.ServerId : SelectedServer?.Id ?? string.Empty;

    private static bool IsSameServer(string? left, string? right) =>
        !string.IsNullOrWhiteSpace(left) && string.Equals(left, right, StringComparison.OrdinalIgnoreCase);

    public string StatusLine { get => _statusLine; set => SetProperty(ref _statusLine, value); }
    public string ServerStatusText { get => _serverStatusText; set => SetProperty(ref _serverStatusText, value); }
    public bool ServerReachable { get => _serverReachable; set => SetProperty(ref _serverReachable, value); }
    public string ServerDetails { get => _serverDetails; set => SetProperty(ref _serverDetails, value); }
    public string AutoApproveText { get => _autoApproveText; set => SetProperty(ref _autoApproveText, value); }
    public bool AutoApproveActive
    {
        get => _autoApproveActive;
        set
        {
            if (!SetProperty(ref _autoApproveActive, value)) return;
            OnPropertyChanged(nameof(AutoApproveButtonText));
        }
    }
    public string AutoApproveButtonText => _autoApproveActive ? "АВТООДОБРЕНИЕ: ВКЛ" : "АВТООДОБРЕНИЕ: ВЫКЛ";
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
    public string EditTlsPin { get => _editTlsPin; set => SetProperty(ref _editTlsPin, value); }
    public string EditDescription { get => _editDescription; set => SetProperty(ref _editDescription, value); }
    public string TlsStatusText { get => _tlsStatusText; set => SetProperty(ref _tlsStatusText, value); }
    public string JoinUrl { get => _joinUrl; set => SetProperty(ref _joinUrl, value); }
    public string JoinWindowsLink { get => _joinWindowsLink; set => SetProperty(ref _joinWindowsLink, value); }
    public string JoinPin { get => _joinPin; set => SetProperty(ref _joinPin, value); }
    public byte[]? JoinQrPng { get => _joinQrPng; set => SetProperty(ref _joinQrPng, value); }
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
        EditTlsPin = server?.TlsPin ?? string.Empty;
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
        if (MoveTargetServer is null || MoveTargetServer.IsDraft ||
            string.Equals(MoveTargetServer.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase))
        {
            MoveTargetServer = ServersForTransfer.FirstOrDefault(s => !string.Equals(s.Id, SelectedServer?.Id, StringComparison.OrdinalIgnoreCase));
        }
    }

    private void RebuildServerTabs()
    {
        ServerTabs.Clear();
        foreach (var server in Servers)
            ServerTabs.Add(new AdminServerTab(server) { IsSelected = ReferenceEquals(server, SelectedServer) });
        ServersForTransfer.Clear();
        foreach (var server in Servers.Where(s => !s.IsDraft))
            ServersForTransfer.Add(server);
        NormalizeMoveTarget();
    }

    private void UpdateSelectedTab()
    {
        foreach (var tab in ServerTabs)
            tab.IsSelected = ReferenceEquals(tab.Profile, SelectedServer);
    }

    private async Task SelectServerChangedAsync()
    {
        ApplySelectedServerToEditor();
        NormalizeMoveTarget();
        await LoadEditorTokenAsync(SelectedServer, default);
        if (!_initialized) return;
        if (SelectedServer is { IsDraft: true })
        {
            ServerStatusText = "новый сервер";
            ServerReachable = false;
            AutoApproveText = "Автоодобрение: —";
            AutoApproveActive = false;
            ServerDetails = "заполните имя и хост, затем СОХРАНИТЬ";
            StatusLine = "новый сервер: заполните настройки";
            ResetTlsView();
            UpdateActionStates();
            return;
        }
        SaveDocument();
        ResetTlsView();
        TlsStatusText = "TLS: проверка...";
        ServerStatusText = "проверка...";
        ServerReachable = false;
        AutoApproveText = "Автоодобрение: —";
        AutoApproveActive = false;
        ServerDetails = "запрос данных с " + (SelectedServer?.Host ?? string.Empty);
        StatusLine = "проверка сервера: " + (SelectedServer?.Name ?? string.Empty);
        await RefreshAsync();
    }

    private void SaveDocument()
    {
        var persisted = Servers.Where(s => !s.IsDraft).ToList();
        if (persisted.Count == 0) return;
        var activeId = SelectedServer is { IsDraft: false } selected ? selected.Id : persisted[0].Id;
        var doc = new ServersDocument
        {
            ActiveServerId = activeId,
            Servers = persisted,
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
            TlsPin = EditTlsPin,
            Description = EditDescription,
        });
        if (profile.TlsPin.Length > 0 && !CertPin.IsValid(profile.TlsPin))
        {
            StatusLine = "TLS pin: нужно 64 hex-символа SHA-256 или пусто";
            return false;
        }
        return true;
    }

    private static bool ServerConnectionChanged(ServerProfile a, ServerProfile b) =>
        !string.Equals(a.Host, b.Host, StringComparison.OrdinalIgnoreCase) ||
        a.SshPort != b.SshPort ||
        !string.Equals(a.SshUser, b.SshUser, StringComparison.Ordinal) ||
        !string.Equals(a.SshKeyPath, b.SshKeyPath, StringComparison.OrdinalIgnoreCase) ||
        !string.Equals(a.RemoteDir, b.RemoteDir, StringComparison.Ordinal) ||
        !string.Equals(a.ControlUrl, b.ControlUrl, StringComparison.OrdinalIgnoreCase) ||
        !string.Equals(a.TlsPin, b.TlsPin, StringComparison.OrdinalIgnoreCase);

    private bool Confirm(string message) => _options.Confirm?.Invoke(message) ?? true;
    private Task<bool> ConfirmAsync(string message) =>
        _options.ConfirmAsync is not null ? _options.ConfirmAsync(message) : Task.FromResult(_options.Confirm?.Invoke(message) ?? true);

    private Task AddServerAsync()
    {
        var baseName = "Новый сервер";
        var name = baseName;
        var n = 2;
        while (Servers.Any(s => string.Equals(s.Name, name, StringComparison.OrdinalIgnoreCase)))
            name = $"{baseName} {n++}";
        var profile = ServerProfile.Normalize(new ServerProfile
        {
            Id = Guid.NewGuid().ToString("N")[..12],
            Name = name,
            Host = string.Empty,
            SshUser = "root",
            SshPort = 22,
            RemoteDir = "/opt/kiberkit-control",
            ControlUrl = "https://kiberkit.duckdns.org",
            IsDraft = true,
        });
        Servers.Add(profile);
        _suppressSelection = true;
        SelectedServer = profile;
        _suppressSelection = false;
        ApplySelectedServerToEditor();
        RebuildServerTabs();
        UpdateSelectedTab();
        DeleteServerCommand.RaiseCanExecuteChanged();
        UpdateActionStates();
        ServersStatus = $"серверов: {Servers.Count(s => !s.IsDraft)}";
        StatusLine = "новый сервер: заполните имя, хост и нажмите СОХРАНИТЬ";
        return Task.CompletedTask;
    }

    private async Task UpdateServerAsync()
    {
        if (!EnsureWrite()) return;
        if (SelectedServer is null || !TryReadEditor(out var edited)) return;
        var existing = SelectedServer;
        var oldId = existing.Id;
        var wasDraft = existing.IsDraft;
        edited.Id = oldId;
        edited.IsDraft = false;
        if (!wasDraft && (ServerConnectionChanged(existing, edited) || !string.IsNullOrWhiteSpace(EditAdminToken)))
        {
            var warning =
                $"ВНИМАНИЕ! Изменение параметров подключения сервера «{existing.Name}» может нарушить работу админки и будущий деплой.\n\n" +
                "• Хост, SSH-порт/пользователь/ключ определяют, куда подключается админка и куда пойдёт установка/обновление.\n" +
                "• Control URL попадёт в public_url при следующем деплое и в пакеты переноса клиентов — неверный адрес сломает API/клиентов.\n" +
                "• Каталог на VPS определяет каталог, файлы которого будут перезаписаны при обновлении.\n" +
                "• Изменение/очистка токена админа может отключить Android-админку.\n\n"
                + "Сохранить изменения?";
            if (!await ConfirmAsync(warning)) return;
        }
        var index = Servers.IndexOf(existing);
        if (index < 0) return;
        Servers[index] = edited;
        if (!string.IsNullOrWhiteSpace(EditAdminToken))
            await _tokens.SetAsync(oldId, EditAdminToken.Trim());
        else
            await _tokens.RemoveAsync(oldId);
        RemoveClient(oldId);
        _suppressSelection = true;
        SelectedServer = edited;
        _suppressSelection = false;
        RebuildServerTabs();
        UpdateSelectedTab();
        DeleteServerCommand.RaiseCanExecuteChanged();
        SaveDocument();
        StatusLine = (wasDraft ? "сервер добавлен: " : "сервер сохранён: ") + edited.Name;
        UpdateActionStates();
        if (_initialized) await RefreshAsync();
    }

    private async Task DeleteServerAsync()
    {
        if (!EnsureWrite()) return;
        if (SelectedServer is null) return;
        var target = SelectedServer;
        if (!target.IsDraft && Servers.Count(s => !s.IsDraft) <= 1)
        {
            StatusLine = "нельзя удалить последний сервер";
            return;
        }
        if (!target.IsDraft && !await ConfirmAsync(
                $"ВНИМАНИЕ! Удалить сервер «{target.Name}» ({target.Host}) из списка админки?\n\n" +
                "• Будут удалены настройки этого сервера и сохранённый токен админа.\n" +
                "• На самом VPS ничего не удаляется: сервер, клиенты и VPN продолжат работать.\n" +
                "• Вернуть запись можно только вручную (нужны хост, SSH-доступ и токен).\n\n"
                + "Продолжить?")) return;
        Servers.Remove(target);
        RemoveClient(target.Id);
        if (!target.IsDraft) await _tokens.RemoveAsync(target.Id);
        _suppressSelection = true;
        SelectedServer = Servers.FirstOrDefault(s => !s.IsDraft) ?? Servers.FirstOrDefault();
        _suppressSelection = false;
        ApplySelectedServerToEditor();
        RebuildServerTabs();
        UpdateSelectedTab();
        SaveDocument();
        DeleteServerCommand.RaiseCanExecuteChanged();
        UpdateActionStates();
        StatusLine = target.IsDraft ? "черновик удалён" : "сервер удалён: " + target.Name;
        if (_initialized) await RefreshAsync();
    }

    private async Task TestSshAsync()
    {
        var server = SelectedServer;
        if (server is null) return;
        if (server.IsDraft) { SshStatus = "сначала сохраните сервер"; return; }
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
        if (!EnsureWrite()) return;
        var server = SelectedServer;
        if (server is null) return;
        if (server.IsDraft) { DeployStatus = "сначала сохраните сервер"; return; }
        var deploy = _options.DeploymentFactory?.Invoke(server);
        if (deploy is null) { DeployStatus = "установка/обновление по SSH доступны только в Windows-админке"; return; }
        var controlUrl = string.IsNullOrWhiteSpace(server.ControlUrl) ? "(не задан)" : server.ControlUrl;
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Установка/обновление Киберкит Сервера на «{server.Name}» ({server.Host}) по SSH.\n\n" +
                "Чем это грозит:\n" +
                "• На VPS будут установлены/обновлены docker.io, Caddy и контейнер amnezia-wg (на чистом VPS — создан wg0.conf).\n" +
                "• Файлы control plane в каталоге на VPS будут перезаписаны; config.json, control.db и admin.token сохраняются, правила шаблона объединяются.\n" +
                "• Caddyfile будет изменён/перезагружен, public_url станет равен Control URL: " + controlUrl + ".\n" +
                "• Активные VPN-туннели могут кратковременно прерваться; неверный Control URL или чужой сервер сломает API и клиентов.\n\n"
                + "Продолжить?")) return;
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

    private async Task<IAdminServerClient> GetClientAsync(ServerProfile server, CancellationToken ct)
    {
        if (server.IsDraft) throw new AdminControlException("сервер не сохранён");
        lock (_clientsLock)
        {
            if (_clients.TryGetValue(server.Id, out var existing)) return existing;
        }
        var client = await _options.ClientFactory(server);
        lock (_clientsLock)
        {
            if (_clients.TryGetValue(server.Id, out var raced)) return raced;
            _clients[server.Id] = client;
        }
        return client;
    }

    private void RemoveClient(string serverId)
    {
        lock (_clientsLock) _clients.Remove(serverId);
    }

    private ServerProfile ResolveServer(string? serverId)
    {
        if (!string.IsNullOrWhiteSpace(serverId))
        {
            var match = Servers.FirstOrDefault(s => string.Equals(s.Id, serverId, StringComparison.OrdinalIgnoreCase));
            if (match is not null) return match;
        }
        if (SelectedServer is { IsDraft: false }) return SelectedServer;
        return Servers.FirstOrDefault(s => !s.IsDraft) ?? throw new AdminControlException("сервер не выбран");
    }

    private sealed record ServerFetchResult(
        ServerProfile Server,
        AdminServerStatus? Status,
        string? ConnectError,
        List<AdminRequestItem> Requests,
        List<AdminClientItem> Clients,
        List<AdminReportRow> Reports);

    private async Task<ServerFetchResult> FetchServerAsync(ServerProfile server, List<string> errors, CancellationToken ct)
    {
        try
        {
            var client = await GetClientAsync(server, ct);
            var statusTask = TryAsync(() => client.GetStatusAsync(ct), server.Name + "/status", errors);
            var requestsTask = TryAsync(() => client.GetRequestsAsync(ct), server.Name + "/requests", errors);
            var clientsTask = TryAsync(() => client.GetClientsAsync(ct), server.Name + "/clients", errors);
            var reportsTask = TryAsync(() => client.GetReportsAsync(ct), server.Name + "/reports", errors);
            await Task.WhenAll(statusTask, requestsTask, clientsTask, reportsTask);

            var requests = new List<AdminRequestItem>();
            if (requestsTask.Result is not null)
            {
                foreach (var item in requestsTask.Result)
                {
                    item.ServerId = server.Id;
                    item.ServerName = server.Name;
                    requests.Add(item);
                }
            }
            var clients = new List<AdminClientItem>();
            if (clientsTask.Result is not null)
            {
                foreach (var item in clientsTask.Result)
                {
                    item.ServerId = server.Id;
                    item.ServerName = server.Name;
                    clients.Add(item);
                }
            }
            var reports = new List<AdminReportRow>();
            if (reportsTask.Result is not null)
            {
                foreach (var item in reportsTask.Result)
                {
                    item.ServerId = server.Id;
                    item.ServerName = server.Name;
                    reports.Add(MapReport(item, server.Name, server.Id));
                }
            }
            return new ServerFetchResult(server, statusTask.Result, null, requests, clients, reports);
        }
        catch (Exception ex)
        {
            lock (errors) errors.Add($"{server.Name}: {ex.Message}");
            return new ServerFetchResult(server, null, ex.Message, [], [], []);
        }
    }

    private void ApplyFetchedSelected(ServerFetchResult? result)
    {
        if (result is null)
        {
            ServerStatusText = "нет подключения";
            ServerReachable = false;
            ServerDetails = SelectedServer?.Host ?? string.Empty;
            return;
        }
        ApplyServer(result.Status);
        if (result.Status is null && result.ConnectError is not null)
        {
            ServerStatusText = "нет подключения";
            ServerReachable = false;
            ServerDetails = result.ConnectError;
        }
        else if (result.Status is null)
        {
            ServerDetails = (SelectedServer?.Host ?? string.Empty) + " — status API недоступен (подробности в строке ошибок)";
        }
    }

    public async Task RefreshAsync(CancellationToken ct = default)
    {
        if (_busy) { _refreshPending = true; return; }
        _busy = true;
        _refreshPending = false;
        RaiseBusyCommands();
        var errors = new List<string>();
        try
        {
            var servers = Servers.Where(s => !s.IsDraft).ToList();
            if (servers.Count == 0)
            {
                ServerStatusText = "сервер не выбран";
                ServerReachable = false;
                return;
            }

            var stopwatch = System.Diagnostics.Stopwatch.StartNew();
            var results = new ServerFetchResult?[servers.Count];
            var tasks = new Task[servers.Count];
            for (var i = 0; i < servers.Count; i++)
            {
                var index = i;
                var server = servers[i];
                tasks[i] = Task.Run(async () =>
                {
                    results[index] = await FetchServerAsync(server, errors, ct).ConfigureAwait(false);
                }, ct);
            }

            var selectedId = SelectedServer is { IsDraft: false } selected ? selected.Id : null;
            var selectedIndex = selectedId is null
                ? -1
                : servers.FindIndex(s => string.Equals(s.Id, selectedId, StringComparison.OrdinalIgnoreCase));
            if (selectedIndex >= 0)
            {
                try { await tasks[selectedIndex]; } catch (Exception) { }
                if (SelectedServer is { IsDraft: false } && string.Equals(SelectedServer.Id, servers[selectedIndex].Id, StringComparison.OrdinalIgnoreCase))
                    ApplyFetchedSelected(results[selectedIndex]);
            }
            try { await Task.WhenAll(tasks); } catch (Exception) { }

            var fetched = results.Where(r => r is not null).Select(r => r!).ToList();
            var requests = fetched.SelectMany(r => r.Requests)
                .OrderByDescending(r => ParseTimestamp(r.Created))
                .ThenByDescending(r => r.IsPending)
                .ToList();
            var clients = fetched.SelectMany(r => r.Clients).ToList();
            var reports = fetched.SelectMany(r => r.Reports).ToList();

            if (selectedIndex < 0 || SelectedServer is not { IsDraft: false })
            {
                ServerStatusText = "новый сервер";
                ServerReachable = false;
                AutoApproveText = "Автоодобрение: —";
                AutoApproveActive = false;
                ServerDetails = "заполните имя и хост, затем СОХРАНИТЬ";
            }
            else if (SelectedServer is { IsDraft: false } && !string.Equals(SelectedServer.Id, selectedId, StringComparison.OrdinalIgnoreCase))
            {
                _refreshPending = true;
            }

            var selectedRequestId = SelectedRequest?.Id;
            var selectedRequestServer = SelectedRequest?.ServerId;
            var selectedClientId = SelectedClient?.Id;
            var selectedClientServer = SelectedClient?.ServerId;
            Requests.Clear();
            foreach (var item in requests) Requests.Add(item);
            Clients.Clear();
            foreach (var item in clients) Clients.Add(item);
            Reports.Clear();
            foreach (var item in reports) Reports.Add(item);
            SelectedRequest = Requests.FirstOrDefault(r => r.Id == selectedRequestId && string.Equals(r.ServerId, selectedRequestServer, StringComparison.OrdinalIgnoreCase))
                ?? Requests.FirstOrDefault(r => r.Id == selectedRequestId);
            SelectedClient = Clients.FirstOrDefault(c => c.Id == selectedClientId && string.Equals(c.ServerId, selectedClientServer, StringComparison.OrdinalIgnoreCase))
                ?? Clients.FirstOrDefault(c => c.Id == selectedClientId);

            RequestsStatus = $"control API: {Requests.Count} заявок · серверов: {servers.Count}";
            ClientsStatus = $"control API: {Clients.Count} клиентов · серверов: {servers.Count}";
            ReportsCountText = Reports.Count.ToString();
            ServersStatus = $"серверов: {servers.Count}";
            StatusLine = errors.Count == 0
                ? $"ok  {DateTime.Now:HH:mm:ss}  {stopwatch.ElapsedMilliseconds} ms"
                : "error: " + string.Join("  |  ", errors);
        }
        finally
        {
            _busy = false;
            RaiseBusyCommands();
            UpdateActionStates();
            if (_refreshPending && !ct.IsCancellationRequested)
            {
                _refreshPending = false;
                _ = RefreshAsync(CancellationToken.None);
            }
        }
    }

    private static DateTimeOffset ParseTimestamp(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return DateTimeOffset.MinValue;
        return DateTimeOffset.TryParse(value, System.Globalization.CultureInfo.InvariantCulture,
            System.Globalization.DateTimeStyles.AssumeUniversal, out var parsed)
            ? parsed
            : DateTimeOffset.MinValue;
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
            ResetTlsView();
            return;
        }
        ServerStatusText = status.Ok ? "ДОСТУПЕН" : "НЕДОСТУПЕН";
        ServerReachable = status.Ok;
        AutoApproveText = status.AutoApprove
            ? "Автоодобрение: ВКЛ" + (string.IsNullOrWhiteSpace(status.AutoApproveUntil) ? string.Empty : " до " + status.AutoApproveUntil)
            : "Автоодобрение: выкл";
        AutoApproveActive = status.AutoApprove;
        ServerDetails =
            $"{status.Container}\npeers: {status.Peers}\n{status.Awg}\n{status.Go}\n" +
            $"версия: {(string.IsNullOrWhiteSpace(status.Version) ? "-" : status.Version)} · правил: {status.ProfileRules}" +
            (string.IsNullOrWhiteSpace(status.PublicUrl) ? string.Empty : "\n" + status.PublicUrl);

        var server = SelectedServer;
        if (server is not null && status.Tls?.Current is { } current && !string.IsNullOrWhiteSpace(current.Url))
        {
            var newUrl = current.Url.Trim().TrimEnd('/');
            var newPin = CertPin.Normalize(current.CertPin) ?? string.Empty;
            if (!string.Equals(server.ControlUrl, newUrl, StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(server.TlsPin, newPin, StringComparison.OrdinalIgnoreCase))
            {
                RemoveClient(server.Id);
                server.ControlUrl = newUrl;
                server.TlsPin = newPin;
                SaveDocument();
                foreach (var tab in ServerTabs) tab.Refresh();
                if (ReferenceEquals(SelectedServer, server))
                {
                    EditControlUrl = server.ControlUrl;
                    EditTlsPin = server.TlsPin;
                }
            }
        }
        UpdateTlsView(status, server);
    }

    private void ResetTlsView()
    {
        TlsStatusText = "TLS: -";
        JoinUrl = string.Empty;
        JoinWindowsLink = string.Empty;
        JoinPin = string.Empty;
        JoinQrPng = null;
    }

    private void UpdateTlsView(AdminServerStatus status, ServerProfile? server)
    {
        var tls = status.Tls;
        var url = (tls?.Current?.Url ?? string.Empty).Trim().TrimEnd('/');
        if (url.Length == 0) url = (status.PublicUrl ?? string.Empty).Trim().TrimEnd('/');
        var pin = CertPin.Normalize(tls?.Current?.CertPin) ?? string.Empty;

        if (tls is null)
        {
            TlsStatusText = url.Length == 0 ? "TLS: нет данных" : "TLS: " + url;
        }
        else if (!tls.Managed)
        {
            TlsStatusText = "TLS: публичный сертификат (без pin)" + (url.Length == 0 ? string.Empty : "\nURL: " + url);
        }
        else
        {
            var text = $"TLS: самоподписанный · поколение {tls.Current?.Id}" +
                       (url.Length == 0 ? string.Empty : "\nURL: " + url) +
                       (pin.Length == 0 ? string.Empty : "\npin: " + pin);
            var generations = tls.Generations ?? [];
            if (generations.Count > 1)
            {
                text += "\nПоколения: " + string.Join(", ", generations.Select(g =>
                    $"{g.Id}{(g.Current ? " (текущее)" : string.Empty)}: клиентов {g.Clients}"));
            }
            TlsStatusText = text;
        }

        JoinPin = pin;
        if (url.Length == 0 || ClientControlUrl.Parse(url) is not { } serverUri)
        {
            JoinUrl = string.Empty;
            JoinWindowsLink = string.Empty;
            JoinQrPng = null;
            return;
        }
        try
        {
            var joinUrl = ServerJoinLink.BuildShareLink(serverUri, pin, server?.Name);
            JoinUrl = joinUrl;
            JoinWindowsLink = ServerJoinLink.Build(serverUri, pin, server?.Name);
            JoinQrPng = joinUrl.Length <= 213 ? QrCode.EncodePng(joinUrl, 4, 4) : null;
        }
        catch (Exception)
        {
            JoinUrl = string.Empty;
            JoinWindowsLink = string.Empty;
            JoinQrPng = null;
        }
    }

    private async Task RotateTlsAsync()
    {
        if (!EnsureWrite()) return;
        var server = SelectedServer;
        if (server is null || server.IsDraft) { StatusLine = "выберите сохранённый сервер"; return; }
        if (!await ConfirmAsync(
                $"Перевыпустить TLS-сертификат сервера <{server.Name}> ({server.Host})?\n\n" +
                "Будет выпущено новое поколение самоподписанного сертификата на новом HTTPS-порту. " +
                "Новые клиенты, QR-код и ссылка сразу переключатся на него. " +
                "Старый сертификат останется в работе, пока на нём есть активные клиенты; " +
                "после их перехода на новый он будет удалён автоматически."))
            return;
        try
        {
            StatusLine = "Ротация TLS-сертификата...";
            var client = await GetClientAsync(server, default);
            var status = await client.RotateTlsAsync();
            ApplyServer(status);
            StatusLine = status.Tls?.Current is { } cur && !string.IsNullOrWhiteSpace(cur.Url)
                ? $"Сертификат перевыпущен: поколение {cur.Id} · {cur.Url}"
                : "Сертификат перевыпущен";
        }
        catch (Exception ex)
        {
            StatusLine = "Ошибка ротации TLS: " + ex.Message;
        }
    }

    private static AdminReportRow MapReport(AdminReportItem item, string serverName = "", string serverId = "")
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
        return new AdminReportRow(item.Created ?? string.Empty, item.ClientId ?? item.RequestId ?? string.Empty, kind, version, url, result, serverName, serverId);
    }

    private static string? ReadString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    private static string ReportText(AdminReportItem item)
    {
        var row = MapReport(item, item.ServerName, item.ServerId);
        return $"{(string.IsNullOrWhiteSpace(row.ServerName) ? string.Empty : row.ServerName + "  ")}{row.Time}  {row.Client}  [{row.Kind}]  {row.Version}  {row.Url}  {row.Result}";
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
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Одобрить заявку {request.Name}?\nСлот: {(slot?.ToString() ?? "авто")}\n\n" +
                "• Будет выделен слот/IP, добавлен VPN-пир и создан активный клиент.\n" +
                "• Отменить доступ можно только отзывом клиента.\n\n"
                + "Продолжить?")) return;
        var server = ResolveServer(request.ServerId);
        await RunActionAsync(async ct =>
        {
            var client = await GetClientAsync(server, ct);
            var r = await client.ApproveAsync(request.Id, slot, ct);
            return r.Slot is null ? $"одобрено: {request.Name}" : $"одобрено: {request.Name}  slot={r.Slot}";
        });
    }

    private async Task RejectAsync()
    {
        if (!EnsureWrite() || SelectedRequest is not { Status: "pending" } request) { StatusLine = "выберите заявку"; return; }
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Отклонить заявку {request.Name}?\n\n" +
                "• Клиент не получит профиль и доступ к VPN.\n" +
                "• Для повторной попытки потребуется новая заявка.\n\n"
                + "Продолжить?")) return;
        var server = ResolveServer(request.ServerId);
        await RunActionAsync(async ct =>
        {
            var client = await GetClientAsync(server, ct);
            await client.RejectAsync(request.Id, ct);
            return $"отклонено: {request.Name}";
        });
    }

    private async Task ReprofileAsync()
    {
        if (!EnsureWrite() || SelectedRequest is not { Status: "approved" } request) { StatusLine = "заявка не одобрена"; return; }
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Перевыпустить профиль для {request.Name}?\n{request.Ip}\n\n" +
                "• На сервере будут заменены профиль и токен устройства; старый профиль перестанет работать.\n" +
                "• Клиенту потребуется получить/импортировать новый профиль.\n\n"
                + "Продолжить?")) return;
        var server = ResolveServer(request.ServerId);
        await RunActionAsync(async ct =>
        {
            var client = await GetClientAsync(server, ct);
            await client.ReprofileAsync(request.Id, ct);
            return $"профиль перевыпущен: {request.Name}";
        });
    }

    private async Task RevokeAsync()
    {
        if (!EnsureWrite() || SelectedClient is not { Status: "active" } selected) { StatusLine = "выберите клиента"; return; }
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Отозвать клиента {selected.Name} ({selected.Ip})?\n\n" +
                "• Клиент сразу потеряет доступ к VPN; его профиль/пир будет удалён с сервера.\n" +
                "• Вернуть доступ можно только новой заявкой/одобрением и перевыпуском профиля.\n" +
                "• Действие необратимо.\n\n"
                + "Продолжить?")) return;
        var server = ResolveServer(selected.ServerId);
        await RunActionAsync(async ct =>
        {
            var client = await GetClientAsync(server, ct);
            await client.RevokeClientAsync(selected.Id, ct);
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
        RotateTlsCommand.RaiseCanExecuteChanged();
        AutoApproveCommand.RaiseCanExecuteChanged();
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
        RotateTlsCommand.RaiseCanExecuteChanged();
        AutoApproveCommand.RaiseCanExecuteChanged();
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
        var sourceServer = ResolveServer(client.ServerId);
        var targetServer = MoveTargetServer;
        if (targetServer is null || targetServer.IsDraft || IsSameServer(sourceServer.Id, targetServer.Id))
        {
            StatusLine = "выберите другой сервер для переноса";
            return;
        }
        if (!await ConfirmAsync(
                $"ВНИМАНИЕ! Перенести клиента {client.Name} ({client.Ip}) с «{sourceServer.Name}» на «{targetServer.Name}»?\n\n" +
                "• На исходном сервере клиент будет отозван — его VPN-доступ прекратится.\n" +
                "• На целевом сервере он получит новый слот/IP, профиль и токен устройства.\n" +
                "• Операция меняет оба сервера; автоматической отмены нет, пакет переноса сохранится в transfers.\n\n"
                + "Продолжить?")) return;

        LastMoveSummary = "перенос...";
        LastMoveProfile = string.Empty;
        LastMoveToken = string.Empty;
        LastMoveTargetInfo = string.Empty;
        LastMovePackagePath = string.Empty;
        try
        {
            var sourceClient = await GetClientAsync(sourceServer, default);
            var export = await sourceClient.ExportClientAsync(client.Id);
            var targetClient = await GetClientAsync(targetServer, default);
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

    private async Task ToggleAutoApproveAsync()
    {
        if (!EnsureWrite()) return;
        var server = SelectedServer;
        if (server is null || server.IsDraft) { StatusLine = "выберите сохранённый сервер"; return; }
        if (_busy) return;
        _busy = true;
        RaiseBusyCommands();
        var enable = !AutoApproveActive;
        var refresh = false;
        try
        {
            if (enable)
            {
                var failures = new List<string>();
                foreach (var other in Servers.Where(s => !s.IsDraft && !IsSameServer(s.Id, server.Id)).ToList())
                {
                    try
                    {
                        var otherClient = await GetClientAsync(other, default);
                        await otherClient.SetAutoApproveAsync(false, default);
                    }
                    catch (Exception ex)
                    {
                        failures.Add($"{other.Name}: {ex.Message}");
                    }
                }
                if (failures.Count > 0)
                {
                    StatusLine = "автоодобрение не включено: не удалось выключить на " + string.Join("; ", failures);
                    return;
                }
            }

            var client = await GetClientAsync(server, default);
            var status = await client.SetAutoApproveAsync(enable, default);
            ApplyServer(status);
            StatusLine = (enable ? "автоодобрение включено: " : "автоодобрение выключено: ") + server.Name;
            refresh = true;
        }
        catch (Exception ex)
        {
            StatusLine = "ошибка автоодобрения: " + ex.Message;
        }
        finally
        {
            _busy = false;
            RaiseBusyCommands();
            UpdateActionStates();
        }
        if (refresh) await RefreshAsync();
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
            var server = ResolveServer(null);
            var client = await GetClientAsync(server, default);
            AdminReportProbes? probes = null;
            if (_options.ProbeFactory is not null)
            {
                try { probes = await _options.ProbeFactory(uri); }
                catch (Exception) { probes = null; }
            }
            var result = await client.SendReportAsync(text, probes);
            var route = (result.Route ?? string.Empty).ToUpperInvariant();
            var label = RouteLabel(route);
            string ruleNote;
            if (route is "DIRECT" or "VPS" or "WARP" && _options.LocalRuleApplier is not null)
            {
                if (!await ConfirmAsync(
                        $"ВНИМАНИЕ! Будет изменено локальное правило маршрутизации ({route}) для {text}.\n\n" +
                        "• Будут изменены rules/base.yaml, server/profile.full.template.yaml, профиль активного клиента и data/runtime.yaml.\n" +
                        "• mihomo будет перезагружен; неверный маршрут может нарушить доступ к ресурсам.\n\n"
                        + "Применить правило?"))
                {
                    ruleNote = "локальное правило не применено (отменено)";
                }
                else
                {
                    try { ruleNote = await _options.LocalRuleApplier(text, route); }
                    catch (Exception ex) { ruleNote = "локальное правило: error: " + ex.Message; }
                }
            }
            else if (!string.IsNullOrWhiteSpace(result.RuleMessage))
            {
                ruleNote = result.RuleMessage!;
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
