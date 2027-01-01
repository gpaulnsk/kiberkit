using System.Collections.ObjectModel;
using System.Text.RegularExpressions;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Mvvm;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Update;
using Kiberkit.Core.WireGuard;
using Microsoft.Maui.ApplicationModel;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Graphics;

namespace Kiberkit.Android.Maui.ViewModels;

public sealed class ClientMainViewModel : ObservableObject
{
    private const string UpdateManifestUrl =
        "https://kiberkit.duckdns.org/updates/android/latest.json";

    private readonly IClientPlatform _platform;
    private readonly string _root;
    private readonly string _privateKeyPath;
    private readonly HttpClient _enrollmentHttp = new() { Timeout = TimeSpan.FromSeconds(30) };
    private EnrollmentClient _enrollment;
    private readonly EnrollmentStateStore _enrollmentState;
    private readonly ProfileInstaller _installer;

    private (string Profile, string Key, WireGuardPeerConfig Peer)? _pendingConnect;
    private string? _installedProfile;
    private bool _busy;
    private bool _updating;
    private bool _tlsChecking;
    private bool _profileChecking;
    private bool _profileLoopStarted;
    private bool _loaded;
    private CancellationTokenSource? _statePoll;
    private UpdateService? _updateService;
    private UpdateManifest? _pendingUpdate;

    private const string PowerIdleColor = "#9A9AA0";
    private string _statusText = "Отключено";
    private Color _statusDotColor = Color.FromArgb("#FF3B30");
    private Brush _powerBrush = new SolidColorBrush(Color.FromArgb(PowerIdleColor));
    private string _powerHintText = "нажмите, чтобы подключить";
    private bool _autostart;
    private string _enrollName = string.Empty;
    private string _enrollStatus = "—";
    private string _reportUrl = string.Empty;
    private string _reportStatus = string.Empty;
    private string _transferStatus = string.Empty;
    private string _updateStatus = "не проверялось";
    private bool _isUpdateProgressVisible;
    private double _updateProgressValue;
    private bool _isSettingsExpanded;
    private bool _isEnrollExpanded;
    private bool _isUpdateExpanded;
    private bool _isAppsExpanded;

    public ClientMainViewModel(IClientPlatform platform)
    {
        _platform = platform ?? throw new ArgumentNullException(nameof(platform));
        _root = _platform.RootPath;
        _privateKeyPath = Path.Combine(_root, "data", "wg-private.key");
        _enrollment = CreateEnrollmentClient();
        _enrollmentState = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        _installer = new ProfileInstaller(_root);

        VersionText = "v" + _platform.AppVersion;
        _enrollName = _platform.DefaultClientName();
        _autostart = _platform.Autostart;

        TogglePowerCommand = new AsyncRelayCommand(TogglePowerAsync);
        OpenVpnSettingsCommand = new RelayCommand(() => _platform.OpenVpnSettings());
        OpenAutostartSettingsCommand = new RelayCommand(() => _platform.OpenAutostartSettings());
        ToggleSettingsCommand = new RelayCommand(() => IsSettingsExpanded = !IsSettingsExpanded);
        ToggleEnrollCommand = new RelayCommand(() => IsEnrollExpanded = !IsEnrollExpanded);
        ToggleUpdateCommand = new RelayCommand(() => IsUpdateExpanded = !IsUpdateExpanded);
        ToggleAppsCommand = new RelayCommand(() => IsAppsExpanded = !IsAppsExpanded);
        ReportCommand = new AsyncRelayCommand(ReportAsync);
        EnrollCommand = new AsyncRelayCommand(() => StartEnrollmentAsync(EnrollName.Trim(), autoConnect: false));
        PollCommand = new AsyncRelayCommand(() => PollOnceAsync(autoConnect: false));
        QrConnectCommand = new AsyncRelayCommand(QrConnectAsync);
        CheckUpdateCommand = new AsyncRelayCommand(CheckUpdateAsync);
        ApplyUpdateCommand = new AsyncRelayCommand(ApplyUpdateAsync, () => _pendingUpdate is not null && !_updating);
        ImportTransferCommand = new AsyncRelayCommand(ImportTransferAsync, () => !_busy);
    }

    public ObservableCollection<AppItemViewModel> Apps { get; } = [];

    public AsyncRelayCommand TogglePowerCommand { get; }
    public RelayCommand OpenVpnSettingsCommand { get; }
    public RelayCommand OpenAutostartSettingsCommand { get; }
    public RelayCommand ToggleSettingsCommand { get; }
    public RelayCommand ToggleEnrollCommand { get; }
    public RelayCommand ToggleUpdateCommand { get; }
    public RelayCommand ToggleAppsCommand { get; }
    public AsyncRelayCommand ReportCommand { get; }
    public AsyncRelayCommand EnrollCommand { get; }
    public AsyncRelayCommand PollCommand { get; }
    public AsyncRelayCommand QrConnectCommand { get; }
    public AsyncRelayCommand CheckUpdateCommand { get; }
    public AsyncRelayCommand ApplyUpdateCommand { get; }
    public AsyncRelayCommand ImportTransferCommand { get; }

    public string VersionText { get; }

    public string StatusText
    {
        get => _statusText;
        set => SetProperty(ref _statusText, value);
    }

    public Color StatusDotColor
    {
        get => _statusDotColor;
        set => SetProperty(ref _statusDotColor, value);
    }

    public Brush PowerBrush
    {
        get => _powerBrush;
        set => SetProperty(ref _powerBrush, value);
    }

    public string PowerHintText
    {
        get => _powerHintText;
        set => SetProperty(ref _powerHintText, value);
    }

    public bool Autostart
    {
        get => _autostart;
        set
        {
            if (!SetProperty(ref _autostart, value)) return;
            _platform.Autostart = value;
        }
    }

    public string EnrollName
    {
        get => _enrollName;
        set => SetProperty(ref _enrollName, value ?? string.Empty);
    }

    public string EnrollStatus
    {
        get => _enrollStatus;
        set => SetProperty(ref _enrollStatus, value);
    }

    public string ReportUrl
    {
        get => _reportUrl;
        set => SetProperty(ref _reportUrl, value ?? string.Empty);
    }

    public string ReportStatus
    {
        get => _reportStatus;
        set => SetProperty(ref _reportStatus, value);
    }

    public string TransferStatus
    {
        get => _transferStatus;
        set => SetProperty(ref _transferStatus, value ?? string.Empty);
    }

    public string UpdateStatus
    {
        get => _updateStatus;
        set => SetProperty(ref _updateStatus, value);
    }

    public bool IsUpdateProgressVisible
    {
        get => _isUpdateProgressVisible;
        set => SetProperty(ref _isUpdateProgressVisible, value);
    }

    public double UpdateProgressValue
    {
        get => _updateProgressValue;
        set => SetProperty(ref _updateProgressValue, value);
    }

    public bool IsSettingsExpanded
    {
        get => _isSettingsExpanded;
        set
        {
            if (!SetProperty(ref _isSettingsExpanded, value)) return;
            OnPropertyChanged(nameof(SettingsHeaderText));
        }
    }

    public string SettingsHeaderText => (_isSettingsExpanded ? "[-]   " : "[+]   ") + "НАСТРОЙКИ";

    public bool IsEnrollExpanded
    {
        get => _isEnrollExpanded;
        set
        {
            if (!SetProperty(ref _isEnrollExpanded, value)) return;
            OnPropertyChanged(nameof(EnrollHeaderText));
        }
    }

    public string EnrollHeaderText => (_isEnrollExpanded ? "[-]   " : "[+]   ") + "РЕГИСТРАЦИЯ НА СЕРВЕРЕ";

    public bool IsUpdateExpanded
    {
        get => _isUpdateExpanded;
        set
        {
            if (!SetProperty(ref _isUpdateExpanded, value)) return;
            OnPropertyChanged(nameof(UpdateHeaderText));
        }
    }

    public string UpdateHeaderText => (_isUpdateExpanded ? "[-]   " : "[+]   ") + "ОБНОВЛЕНИЕ";

    public bool IsAppsExpanded
    {
        get => _isAppsExpanded;
        set
        {
            if (!SetProperty(ref _isAppsExpanded, value)) return;
            OnPropertyChanged(nameof(AppsHeaderText));
        }
    }

    public string AppsHeaderText => (_isAppsExpanded ? "[-]   " : "[+]   ") + "ПРИЛОЖЕНИЯ ЧЕРЕЗ VPN";

    public async Task OnLoadedAsync()
    {
        if (_loaded) return;
        _loaded = true;
        EnsureProfileUpdateLoop();

        if (!string.IsNullOrWhiteSpace(_platform.AutoEnroll))
        {
            var name = _platform.AutoEnroll;
            _platform.AutoEnroll = null;
            await StartEnrollmentAsync(name, autoConnect: true);
            return;
        }

        RefreshEnrollmentStatus();
        await ProcessPendingJoinAsync();
        await CheckTlsAsync();

        if (_platform.AutoStart)
        {
            _platform.AutoStart = false;
            await ConnectAsync();
            return;
        }

        var state = _enrollmentState.Load();
        if (state is not null && !string.Equals(state.Status, "approved", StringComparison.OrdinalIgnoreCase))
            _ = PollLoopAsync(autoConnect: false);
    }

    /// <summary>Applies a pending kiberkit://enroll link and selects that server for enrollment.</summary>
    public async Task<bool> ProcessPendingJoinAsync()
    {
        var path = Path.Combine(_root, "data", "pending-join.txt");
        if (!File.Exists(path)) return false;
        string link;
        try
        {
            link = (await File.ReadAllTextAsync(path)).Trim();
            File.Delete(path);
        }
        catch (Exception)
        {
            return false;
        }
        if (link.Length == 0) return false;
        try
        {
            var data = ServerJoinLinkApplier.Apply(_root, link);
            _enrollment = CreateEnrollmentClient();
            var message = "Сервер выбран: " + data.Server.AbsoluteUri.TrimEnd('/') +
                          (data.Pin.Length > 0 ? " · сертификат закреплён" : string.Empty);
            EnrollStatus = message;
            StatusText = "Сервер выбран";
            IsEnrollExpanded = true;
            await Task.CompletedTask;
            return true;
        }
        catch (Exception ex)
        {
            EnrollStatus = "Ссылка kiberkit://: " + ex.Message;
            return false;
        }
    }

    /// <summary>Checks the certificate generation and switches to the new URL/pin after rotation.</summary>
    private async Task CheckTlsAsync()
    {
        if (_tlsChecking) return;
        var profilePath = FindProfilePath();
        var profileDir = profilePath is null ? null : Path.GetDirectoryName(profilePath);
        var clientDir = profileDir is null ? null : Path.GetDirectoryName(profileDir);
        if (clientDir is null) return;
        var tokenPath = Path.Combine(clientDir, "device-token.txt");
        if (!File.Exists(tokenPath)) return;
        var profile = Path.GetFileName(clientDir);
        _tlsChecking = true;
        try
        {
            var token = (await File.ReadAllTextAsync(tokenPath)).Trim();
            if (token.Length == 0) return;
            var outcome = await ServerTlsSync.CheckinAsync(_root, profile, token, null);
            if (outcome.Changed)
            {
                _enrollment = CreateEnrollmentClient();
                EnrollStatus = "Сертификат сервера обновлён";
                StatusText = "Сертификат обновлён";
            }
        }
        catch (Exception)
        {
        }
        finally
        {
            _tlsChecking = false;
        }
    }

    private void EnsureProfileUpdateLoop()
    {
        if (_profileLoopStarted) return;
        _profileLoopStarted = true;
        _ = RunProfileUpdateLoopAsync();
    }

    private async Task RunProfileUpdateLoopAsync()
    {
        await CheckProfileUpdateAsync();
        while (true)
        {
            await Task.Delay(TimeSpan.FromHours(1));
            await CheckProfileUpdateAsync();
        }
    }

    private async Task CheckProfileUpdateAsync()
    {
        if (_profileChecking) return;
        _profileChecking = true;
        try
        {
            var profilePath = FindProfilePath();
            var profileDir = profilePath is null ? null : Path.GetDirectoryName(profilePath);
            var clientDir = profileDir is null ? null : Path.GetDirectoryName(profileDir);
            if (profilePath is null || clientDir is null) return;
            var tokenPath = Path.Combine(clientDir, "device-token.txt");
            if (!File.Exists(tokenPath)) return;
            var token = (await File.ReadAllTextAsync(tokenPath)).Trim();
            if (token.Length == 0) return;
            var profile = Path.GetFileName(clientDir);
            var result = await ProfileSync.CheckAndApplyAsync(_root, profile, profilePath, token);
            if (!result.Updated) return;
            _enrollment = CreateEnrollmentClient();
            EnrollStatus = "профиль обновлён";
            StatusText = "Профиль обновлён";
            var state = _platform.CurrentVpnState;
            if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase) ||
                state.StartsWith("starting", StringComparison.OrdinalIgnoreCase))
            {
                Disconnect();
                await ConnectAsync();
            }
        }
        catch (Exception)
        {
            // Keep the current profile and retry on the next hourly check.
        }
        finally
        {
            _profileChecking = false;
        }
    }

    public void OnAppearing()
    {
        if (Apps.Count == 0) LoadApps();
        if (_updating)
        {
            _updating = false;
            IsUpdateProgressVisible = false;
            UpdateProgressValue = 0;
            UpdateStatus = string.Empty;
            ApplyUpdateCommand.RaiseCanExecuteChanged();
        }

        _statePoll?.Cancel();
        var cts = new CancellationTokenSource();
        _statePoll = cts;
        _ = PollVpnStateAsync(cts.Token);
    }

    public void OnDisappearing()
    {
        _statePoll?.Cancel();
    }

    private async Task TogglePowerAsync()
    {
        var state = _platform.CurrentVpnState;
        if (state.StartsWith("starting", StringComparison.OrdinalIgnoreCase)) return;
        if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase))
            Disconnect();
        else
            await ConnectAsync();
    }

    private void SetPowerVisual(string color, string hint)
    {
        var c = Color.FromArgb(color);
        PowerBrush = new SolidColorBrush(c);
        PowerHintText = hint;
    }

    private async Task ReportAsync()
    {
        var url = ReportUrl.Trim();
        if (string.IsNullOrEmpty(url) ||
            !Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            ReportStatus = "введите ссылку http(s)";
            return;
        }

        var profilePath = FindProfilePath();
        var profileDir = profilePath is null ? null : Path.GetDirectoryName(profilePath);
        var clientDir = profileDir is null ? null : Path.GetDirectoryName(profileDir);
        var tokenPath = clientDir is null ? null : Path.Combine(clientDir, "device-token.txt");
        if (tokenPath is null || !File.Exists(tokenPath))
        {
            ReportStatus = "нет токена устройства (сначала регистрация)";
            return;
        }

        try
        {
            var token = (await File.ReadAllTextAsync(tokenPath)).Trim();
            var ack = await _enrollment.SendReportAsync(token, new DiagnosticReport
            {
                Url = url,
                Route = "client-link",
                ClientVersion = _platform.AppVersion,
            });
            ReportStatus = string.IsNullOrWhiteSpace(ack.Result)
                ? "ссылка отправлена"
                : "отправлено · " + ack.Result;
            ReportUrl = string.Empty;
        }
        catch (Exception ex)
        {
            ReportStatus = "error: " + ex.Message;
        }
    }

    private async Task PollVpnStateAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            RefreshVpnState();
            try
            {
                await Task.Delay(2000, token);
            }
            catch (TaskCanceledException)
            {
                return;
            }
        }
    }

    private void RefreshVpnState()
    {
        var state = _platform.CurrentVpnState;
        if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                StatusText = "Подключено";
                StatusDotColor = Color.FromArgb("#30D158");
                SetPowerVisual("#30D158", "нажмите, чтобы отключить");
            });
        }
        else if (state.StartsWith("starting", StringComparison.OrdinalIgnoreCase) ||
                 state.StartsWith("reconnecting", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                StatusText = "Подключение...";
                StatusDotColor = Color.FromArgb("#FF9F0A");
                SetPowerVisual("#FF9F0A", "подключение...");
            });
        }
        else if (state.StartsWith("stopped", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                var empty = _platform.EffectiveAllowlistCount() == 0;
                if (empty)
                    StatusText = "нет приложений";
                else if (StatusText is "Подключено" or "Подключение..." or "Отключено" or "нет приложений")
                    StatusText = "Отключено";
                StatusDotColor = Color.FromArgb("#FF3B30");
                SetPowerVisual(PowerIdleColor, empty
                    ? "отметьте приложения — трафик напрямую"
                    : "нажмите, чтобы подключить");
            });
        }
    }

    private async Task QrConnectAsync()
    {
        if (_busy) return;
        _busy = true;
        string? raw;
        try
        {
            EnrollStatus = "QR: сканирование...";
            raw = await _platform.ScanQrAsync();
        }
        catch (Exception ex)
        {
            EnrollStatus = "QR: ошибка сканирования: " + ex.Message;
            return;
        }
        finally
        {
            _busy = false;
        }

        if (string.IsNullOrWhiteSpace(raw))
        {
            EnrollStatus = "QR: сканирование отменено";
            return;
        }
        var data = ServerJoinLink.Parse(raw);
        if (data is null)
        {
            EnrollStatus = "QR: это не ссылка Киберкит";
            return;
        }
        try
        {
            new ClientServerSettingsStore(_root).Save(data.Server.AbsoluteUri, data.Pin, data.Name);
        }
        catch (Exception ex)
        {
            EnrollStatus = "QR: ошибка сохранения сервера: " + ex.Message;
            return;
        }
        _enrollment = CreateEnrollmentClient();
        IsEnrollExpanded = true;
        if (string.IsNullOrWhiteSpace(EnrollName)) EnrollName = _platform.DefaultClientName();
        StatusText = "Регистрация на сервере";
        await StartEnrollmentAsync(EnrollName.Trim(), autoConnect: true, allowReregister: true);
    }

    private async Task StartEnrollmentAsync(string? name, bool autoConnect, bool allowReregister = false)
    {
        if (_busy) return;
        if (string.IsNullOrWhiteSpace(name) || !Regex.IsMatch(name, "^[A-Za-z0-9_-]{1,40}$"))
        {
            EnrollStatus = "имя: латиница, цифры, - и _, до 40";
            return;
        }

        _busy = true;
        try
        {
            var state = _enrollmentState.Load();
            if (!allowReregister && state is { Status: "approved" } && FindProfilePath() is not null)
            {
                EnrollStatus = "профиль уже установлен";
                return;
            }

            EnrollStatus = "ключ и заявка...";
            var (privateKey, publicKey) = WireGuardKeys.Generate();
            Directory.CreateDirectory(Path.GetDirectoryName(_privateKeyPath)!);
            var backupPath = _privateKeyPath + ".bak";
            if (File.Exists(_privateKeyPath)) File.Copy(_privateKeyPath, backupPath, overwrite: true);
            else if (File.Exists(backupPath)) File.Delete(backupPath);
            await File.WriteAllTextAsync(_privateKeyPath, privateKey);

            try
            {
                var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
                await service.StartAsync(name, _platform.MachineId, publicKey, _platform.OsVersion, _platform.AppVersion);
                if (File.Exists(backupPath)) File.Delete(backupPath);
                EnrollStatus = "заявка отправлена, ждём одобрения";
                _ = PollLoopAsync(autoConnect);
            }
            catch
            {
                if (File.Exists(backupPath)) File.Move(backupPath, _privateKeyPath, overwrite: true);
                throw;
            }
        }
        catch (Exception ex)
        {
            EnrollStatus = "error: " + ex.GetType().Name + ": " + ex.Message +
                           (ex.InnerException is null ? string.Empty : " / " + ex.InnerException.Message);
            _platform.LogInfo("KiberkitEnroll", ex.ToString());
        }
        finally
        {
            _busy = false;
        }
    }

    private async Task PollLoopAsync(bool autoConnect)
    {
        for (var attempt = 0; attempt < 60; attempt++)
        {
            await Task.Delay(4000);
            if (await PollOnceAsync(autoConnect)) return;
        }

        EnrollStatus = "одобрение не получено";
    }

    private async Task<bool> PollOnceAsync(bool autoConnect)
    {
        var state = _enrollmentState.Load();
        if (state is null) return false;

        try
        {
            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            var result = await service.PollAsync();
            if (!result.Installed || result.Install is null)
            {
                if (string.Equals(result.Status, "rejected", StringComparison.OrdinalIgnoreCase))
                {
                    EnrollStatus = "заявка отклонена";
                    return true;
                }
                if (string.Equals(result.Status, "expired", StringComparison.OrdinalIgnoreCase))
                {
                    EnrollStatus = "заявка истекла";
                    return true;
                }
                return false;
            }

            _installedProfile = result.Install.YamlPath;
            _enrollment = CreateEnrollmentClient();
            EnrollStatus = "профиль установлен: " + result.Install.Name;
            if (autoConnect) await ConnectAsync();
            return true;
        }
        catch (Exception ex)
        {
            EnrollStatus = "ошибка опроса: " + ex.Message;
            return false;
        }
    }

    private EnrollmentClient CreateEnrollmentClient()
    {
        var profilePath = FindProfilePath();
        var profileName = profilePath is null
            ? null
            : Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(profilePath)) ?? string.Empty);
        var connection = ClientControlUrl.Resolve(null, _root, profileName);
        return EnrollmentClient.CreatePinned(connection.BaseUri, connection.Pin);
    }

    private async Task ImportTransferAsync()
    {
        if (_busy) return;
        _busy = true;
        try
        {
            var json = await _platform.PickTransferJsonAsync();
            if (string.IsNullOrWhiteSpace(json)) return;
            var vpnState = _platform.CurrentVpnState;
            if (vpnState.StartsWith("connected", StringComparison.OrdinalIgnoreCase) ||
                vpnState.StartsWith("starting", StringComparison.OrdinalIgnoreCase))
            {
                Disconnect();
            }
            var result = ClientTransferImporter.ImportJson(_root, json);
            _installedProfile = result.YamlPath;
            _enrollment = CreateEnrollmentClient();
            RefreshEnrollmentStatus();
            var target = string.IsNullOrWhiteSpace(result.TargetServer) ? string.Empty : " → " + result.TargetServer;
            var slot = result.Slot is null ? string.Empty : $", слот {result.Slot}";
            var ip = string.IsNullOrWhiteSpace(result.Ip) ? string.Empty : $", {result.Ip}";
            TransferStatus = "перенос применён: " + result.Name + target + slot + ip;
            StatusText = "пакет переноса применён";
        }
        catch (Exception ex)
        {
            TransferStatus = "ошибка импорта: " + ex.Message;
        }
        finally
        {
            _busy = false;
        }
    }

    private void RefreshEnrollmentStatus()
    {
        var state = _enrollmentState.Load();
        if (state is null)
        {
            EnrollStatus = "заявка не отправлена";
            return;
        }

        EnrollName = state.Name;
        EnrollStatus = state.Status.ToLowerInvariant() switch
        {
            "approved" => "одобрено: " + state.Name,
            "rejected" => "заявка отклонена",
            "expired" => "заявка истекла",
            _ => "ожидает одобрения: " + state.Name,
        };
    }

    private async Task ConnectAsync()
    {
        try
        {
            if (_platform.EffectiveAllowlistCount() == 0)
            {
                StatusText = "нет приложений";
                StatusDotColor = Color.FromArgb("#FF3B30");
                SetPowerVisual(PowerIdleColor, "отметьте приложения — трафик напрямую");
                return;
            }

            var profilePath = FindProfilePath();
            var keyPath = File.Exists(_privateKeyPath) ? _privateKeyPath : FindKeyPath();
            if (profilePath is null || keyPath is null)
            {
                StatusText = "нет профиля или ключа (сначала регистрация)";
                return;
            }

            var profile = await File.ReadAllTextAsync(profilePath);
            var key = (await File.ReadAllTextAsync(keyPath)).Trim();
            var peer = WireGuardUapi.ParseProfile(profile);

            if (_platform.NeedsVpnConsent())
            {
                _pendingConnect = (profile, key, peer);
                StatusText = "подтвердите VPN";
                var consent = await _platform.RequestVpnConsentAsync();
                if (consent && _pendingConnect is { } pending) StartService(pending.Profile, pending.Key, pending.Peer);
                else StatusText = "VPN не разрешён";
                return;
            }

            StartService(profile, key, peer);
        }
        catch (Exception ex)
        {
            StatusText = "error: " + ex.Message;
        }
    }

    private string? FindProfilePath()
    {
        if (_installedProfile is not null && File.Exists(_installedProfile)) return _installedProfile;

        var configs = Path.Combine(_root, "configs");
        if (Directory.Exists(configs))
        {
            var files = Directory.GetFiles(configs, "*.yaml", SearchOption.AllDirectories);
            if (files.Length > 0) return files[0];
        }

        var external = _platform.ExternalFilesDir;
        if (external is not null)
        {
            var path = Path.Combine(external, "vpn-profile.yaml");
            if (File.Exists(path)) return path;
        }

        return null;
    }

    private string? FindKeyPath()
    {
        var external = _platform.ExternalFilesDir;
        if (external is not null)
        {
            var path = Path.Combine(external, "wg-private.key");
            if (File.Exists(path)) return path;
        }

        return null;
    }

    private void StartService(string profile, string key, WireGuardPeerConfig peer)
    {
        _platform.StartVpnService(profile, key, peer);
        StatusText = "VPN запускается";
        _ = WaitForMihomoAsync();
    }

    private void Disconnect()
    {
        _platform.StopVpnService();
        StatusText = "Отключено";
        StatusDotColor = Color.FromArgb("#FF3B30");
        SetPowerVisual(PowerIdleColor, "нажмите, чтобы подключить");
    }

    private async Task WaitForMihomoAsync()
    {
        await Task.Delay(2000);

        var dir = Path.Combine(_root, "vpn");
        for (var attempt = 0; attempt < 30; attempt++)
        {
            try
            {
                var statePath = Path.Combine(dir, "state.txt");
                if (File.Exists(statePath))
                {
                    var state = File.ReadAllText(statePath).Trim();
                    if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase))
                    {
                        _platform.LogInfo("KiberkitVpn", "state: " + state);
                        MainThread.BeginInvokeOnMainThread(() => { StatusText = "Подключено"; });
                        return;
                    }
                }
            }
            catch (Exception)
            {
            }

            await Task.Delay(1000);
        }

        MainThread.BeginInvokeOnMainThread(() => { StatusText = "VPN не ответил"; });
    }

    private async Task CheckUpdateAsync()
    {
        try
        {
            UpdateStatus = "проверка...";
            _updateService = new UpdateService(
                new HttpClient { Timeout = TimeSpan.FromSeconds(30) },
                new Uri(UpdateManifestUrl));
            var manifest = await _updateService.FetchManifestAsync();
            if (UpdateService.CompareVersions(_platform.AppVersion, manifest.Version) > 0)
            {
                _pendingUpdate = manifest;
                UpdateStatus = "доступно " + manifest.Version;
                ApplyUpdateCommand.RaiseCanExecuteChanged();
            }
            else
            {
                _pendingUpdate = null;
                UpdateStatus = "обновлений нет";
                ApplyUpdateCommand.RaiseCanExecuteChanged();
            }
        }
        catch (Exception ex)
        {
            UpdateStatus = "error: " + ex.Message;
        }
    }

    private async Task ApplyUpdateAsync()
    {
        if (_updating) return;
        if (_pendingUpdate is null || _updateService is null) return;
        _updating = true;
        ApplyUpdateCommand.RaiseCanExecuteChanged();

        try
        {
            if (!_platform.CanRequestPackageInstalls())
            {
                UpdateStatus = "разрешите установку из Kiberkit";
                _platform.OpenInstallPermissionSettings();
                _updating = false;
                ApplyUpdateCommand.RaiseCanExecuteChanged();
                return;
            }

            UpdateStatus = "скачивание...";
            IsUpdateProgressVisible = true;
            UpdateProgressValue = 0;
            var progress = new Progress<double>(value => MainThread.BeginInvokeOnMainThread(() =>
            {
                UpdateProgressValue = value;
                UpdateStatus = $"скачивание {value:P0}";
            }));
            var cache = _platform.CacheDirectory;
            foreach (var old in Directory.GetFiles(cache, "kiberkit-update*.apk"))
            {
                try { File.Delete(old); } catch (Exception) { }
            }
            var apk = Path.Combine(cache, $"kiberkit-update-{DateTime.Now:yyyyMMddHHmmss}.apk");
            await _updateService.DownloadAsync(_pendingUpdate, apk, progress);
            UpdateProgressValue = 1;
            UpdateStatus = "открываю установщик...";

            _platform.OpenInstaller(apk);
        }
        catch (Exception ex)
        {
            _updating = false;
            ApplyUpdateCommand.RaiseCanExecuteChanged();
            IsUpdateProgressVisible = false;
            UpdateStatus = "error: " + ex.Message;
        }
    }

    private void LoadApps()
    {
        var included = _platform.LoadAllowlist();
        var apps = _platform.GetInstalledApps()
            .OrderBy(app => app.Label, StringComparer.CurrentCultureIgnoreCase)
            .Select(app => new AppItemViewModel(app.Package, app.Label, included.Contains(app.Package), OnAppIncludedChanged));

        foreach (var app in apps) Apps.Add(app);
    }

    private void OnAppIncludedChanged(AppItemViewModel item, bool included)
    {
        _platform.SetAllowlist(item.Package, included);

        if (!included && _platform.EffectiveAllowlistCount() == 0)
        {
            var state = _platform.CurrentVpnState;
            if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase) ||
                state.StartsWith("starting", StringComparison.OrdinalIgnoreCase))
            {
                Disconnect();
                StatusText = "нет приложений";
                SetPowerVisual(PowerIdleColor, "VPN отключён: нет приложений");
            }
        }
    }
}
