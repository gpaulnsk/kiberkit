using System.Collections.ObjectModel;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Diagnostics;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Mvvm;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Settings;
using Kiberkit.Core.Update;
using Kiberkit.Core.Windows.Core;
using Kiberkit.Core.Windows.Security;

namespace Kiberkit.Windows.Wpf.ViewModels;

public sealed record CheckRow(string Url, string Mode, int Code, double Time, string Error);

/// <summary>State and commands of the main client window.</summary>
public sealed class ClientMainViewModel : ObservableObject, IDisposable
{
    private readonly string _root;
    private readonly SettingsStore _settingsStore;
    private readonly SecretStore _secrets;
    private readonly IClientCoreService _core;
    private readonly ISystemProxyService _proxy;
    private readonly IAutostartService _autostart;
    private readonly IUpdateLaunchService _updateLauncher;
    private ClientSettings _settings;
    private EnrollmentClient _enrollment;
    private readonly HttpClient _enrollmentHttp;
    private readonly EnrollmentStateStore _enrollmentState;
    private readonly ProfileInstaller _installer;
    private readonly string _headerVersion;
    private readonly string _versionText;

    private string? _profilePath;
    private bool _busy;
    private bool _polling;
    private bool _tlsChecking;
    private bool _profileChecking;
    private DateTimeOffset _lastProfileCheck = DateTimeOffset.MinValue;
    private int _ticks;
    private bool _disposed;
    private bool _initialized;
    private bool _suppressAutostart = true;
    private UpdateManifest? _pendingUpdate;
    private UpdateService? _updateService;

    private bool _isCoreRunning;
    private string _statusLine = string.Empty;
    private string _connectionStatus = "Отключено";
    private string _coreState = "остановлено";
    private string _trayText = "Kiberkit";
    private string _activePage = "power";
    private string _proxyPortText = "7890";
    private string _dnsPortText = "1053";
    private string _apiPortText = "9090";
    private bool _systemProxy = true;
    private bool _autostartEnabled;
    private bool _isConnectCardOpen = true;
    private bool _isAutostartCardOpen;
    private bool _isSettingsCardOpen;
    private bool _isUpdateCardOpen;
    private bool _isEnrollCardOpen;
    private bool _isReportCardOpen;
    private string _profileName = "не найден";
    private string _enrollName = string.Empty;
    private string _enrollStatus = "заявка не отправлена";
    private string _reportUrl = string.Empty;
    private string _reportStatus = string.Empty;
    private string _checkUrl = "https://www.gstatic.com/generate_204";
    private string _checkStatus = string.Empty;
    private string _logText = string.Empty;
    private string _updateStateText = "не проверялось";
    private double _updateProgress;
    private bool _isUpdateProgressVisible;

    public ClientMainViewModel()
        : this(ClientPlatform.Create())
    {
    }

    public ClientMainViewModel(ClientPlatform platform)
    {
        ArgumentNullException.ThrowIfNull(platform);

        _root = platform.Root;
        _core = platform.Core;
        _proxy = platform.Proxy;
        _autostart = platform.Autostart;
        _updateLauncher = platform.UpdateLauncher;

        _settingsStore = new SettingsStore(Path.Combine(_root, "settings.json"));
        _secrets = new SecretStore(Path.Combine(_root, "data", "secret.txt"));
        _settings = _settingsStore.Load();

        _enrollmentHttp = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
        _enrollment = CreateEnrollmentClient();
        _enrollmentState = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        _installer = new ProfileInstaller(_root);

        _headerVersion = "v" + CurrentVersion;
        _versionText = "версия " + CurrentVersion;
        _proxyPortText = _settings.ProxyPort.ToString();
        _dnsPortText = _settings.DnsPort.ToString();
        _apiPortText = _settings.ApiPort.ToString();
        _systemProxy = _settings.SystemProxy;
        _autostartEnabled = _autostart.IsEnabled();
        _enrollName = Environment.MachineName.ToLowerInvariant();

        ConnectCommand = new AsyncRelayCommand(ConnectAsync, () => !_busy && !_isCoreRunning);
        DisconnectCommand = new AsyncRelayCommand(
            () =>
            {
                Disconnect();
                return Task.CompletedTask;
            },
            () => !_busy && _isCoreRunning);
        ReloadProfileCommand = new AsyncRelayCommand(
            () =>
            {
                ReloadProfile();
                return Task.CompletedTask;
            },
            () => !_busy);
        EnrollCommand = new AsyncRelayCommand(EnrollAsync, () => !_busy);
        ReportCommand = new AsyncRelayCommand(ReportAsync);
        CheckUpdateCommand = new AsyncRelayCommand(CheckUpdateAsync, () => !_busy);
        ApplyUpdateCommand = new AsyncRelayCommand(ApplyUpdateAsync, () => !_busy && _pendingUpdate is not null);
        ImportTransferCommand = new AsyncRelayCommand(ImportTransferAsync, () => !_busy && !_isCoreRunning);
        SaveSettingsCommand = new AsyncRelayCommand(SaveSettingsAsync);
        CheckProxyCommand = new AsyncRelayCommand(() => RunCheckAsync(proxyMode: true));
        CheckDirectCommand = new AsyncRelayCommand(() => RunCheckAsync(proxyMode: false));
        RunDiagnosticsCommand = new AsyncRelayCommand(RunDiagnosticsAsync);
        ShowPageCommand = new AsyncRelayCommand<string>(page =>
        {
            ShowPage(page);
            return Task.CompletedTask;
        });
        ToggleCardCommand = new AsyncRelayCommand<string>(key =>
        {
            ToggleCard(key);
            return Task.CompletedTask;
        });

        foreach (var command in new[]
                 {
                     ConnectCommand, DisconnectCommand, ReloadProfileCommand, EnrollCommand, ReportCommand,
                     CheckUpdateCommand, ApplyUpdateCommand, ImportTransferCommand, SaveSettingsCommand, CheckProxyCommand,
                     CheckDirectCommand, RunDiagnosticsCommand,
                 })
        {
            command.OnError = HandleCommandError;
        }

        try
        {
            _proxy.RestoreIfDead(_settings.ProxyPort);
        }
        catch (Exception ex)
        {
            _statusLine = "proxy check: " + ex.Message;
        }

        _suppressAutostart = false;
    }

    public event EventHandler? ExitRequested;

    public static string CurrentVersion =>
        (typeof(ClientMainViewModel).Assembly.GetName().Version ?? new Version(0, 0, 0)).ToString(3);

    public AsyncRelayCommand ConnectCommand { get; }

    public AsyncRelayCommand DisconnectCommand { get; }

    public AsyncRelayCommand ReloadProfileCommand { get; }

    public AsyncRelayCommand EnrollCommand { get; }

    public AsyncRelayCommand ReportCommand { get; }

    public AsyncRelayCommand CheckUpdateCommand { get; }

    public AsyncRelayCommand ApplyUpdateCommand { get; }

    public AsyncRelayCommand ImportTransferCommand { get; }

    public AsyncRelayCommand SaveSettingsCommand { get; }

    public AsyncRelayCommand CheckProxyCommand { get; }

    public AsyncRelayCommand CheckDirectCommand { get; }

    public AsyncRelayCommand RunDiagnosticsCommand { get; }

    public AsyncRelayCommand<string> ShowPageCommand { get; }

    public AsyncRelayCommand<string> ToggleCardCommand { get; }

    public ObservableCollection<CheckRow> Checks { get; } = [];

    public string HeaderVersion => _headerVersion;

    public string VersionText => _versionText;

    public bool IsBusy => _busy;

    public bool IsCoreRunning
    {
        get => _isCoreRunning;
        private set => SetProperty(ref _isCoreRunning, value);
    }

    public string StatusLine
    {
        get => _statusLine;
        private set => SetProperty(ref _statusLine, value);
    }

    public string ConnectionStatus
    {
        get => _connectionStatus;
        private set => SetProperty(ref _connectionStatus, value);
    }

    public string CoreState
    {
        get => _coreState;
        private set => SetProperty(ref _coreState, value);
    }

    public string TrayText
    {
        get => _trayText;
        private set => SetProperty(ref _trayText, value);
    }

    public string ActivePage
    {
        get => _activePage;
        private set
        {
            if (!SetProperty(ref _activePage, value)) return;
            OnPropertyChanged(nameof(IsPowerPage));
            OnPropertyChanged(nameof(IsSettingsPage));
            OnPropertyChanged(nameof(IsProfilePage));
            OnPropertyChanged(nameof(IsDiagPage));
        }
    }

    public bool IsPowerPage => _activePage == "power";

    public bool IsSettingsPage => _activePage == "settings";

    public bool IsProfilePage => _activePage == "profile";

    public bool IsDiagPage => _activePage == "diag";

    public bool IsConnectCardOpen => _isConnectCardOpen;

    public bool IsAutostartCardOpen => _isAutostartCardOpen;

    public bool IsSettingsCardOpen => _isSettingsCardOpen;

    public bool IsUpdateCardOpen => _isUpdateCardOpen;

    public bool IsEnrollCardOpen => _isEnrollCardOpen;

    public bool IsReportCardOpen => _isReportCardOpen;

    public string ConnectHeader => CardHeader(_isConnectCardOpen, "ПОДКЛЮЧЕНИЕ");

    public string AutostartHeader => CardHeader(_isAutostartCardOpen, "АВТОЗАПУСК");

    public string SettingsHeader => CardHeader(_isSettingsCardOpen, "СОСТОЯНИЕ");

    public string UpdateHeader => CardHeader(_isUpdateCardOpen, "ОБНОВЛЕНИЕ");

    public string EnrollHeader => CardHeader(_isEnrollCardOpen, "РЕГИСТРАЦИЯ НА СЕРВЕРЕ");

    public string ReportHeader => CardHeader(_isReportCardOpen, "ПРОВЕРКА ССЫЛОК");

    public string ProxyPortText
    {
        get => _proxyPortText;
        set => SetProperty(ref _proxyPortText, value ?? string.Empty);
    }

    public string DnsPortText
    {
        get => _dnsPortText;
        set => SetProperty(ref _dnsPortText, value ?? string.Empty);
    }

    public string ApiPortText
    {
        get => _apiPortText;
        set => SetProperty(ref _apiPortText, value ?? string.Empty);
    }

    public bool SystemProxy
    {
        get => _systemProxy;
        set => SetProperty(ref _systemProxy, value);
    }

    public bool AutostartEnabled
    {
        get => _autostartEnabled;
        set
        {
            if (!SetProperty(ref _autostartEnabled, value)) return;
            if (_suppressAutostart) return;

            try
            {
                if (value) _autostart.Set();
                else _autostart.Remove();
                StatusLine = value ? "автозапуск включён" : "автозапуск выключен";
            }
            catch (Exception ex)
            {
                StatusLine = "error: " + ex.Message;
            }
        }
    }

    public string ProfileName
    {
        get => _profileName;
        private set => SetProperty(ref _profileName, value);
    }

    public string EnrollName
    {
        get => _enrollName;
        set => SetProperty(ref _enrollName, value ?? string.Empty);
    }

    public string EnrollStatus
    {
        get => _enrollStatus;
        private set => SetProperty(ref _enrollStatus, value);
    }

    public string ReportUrl
    {
        get => _reportUrl;
        set
        {
            if (SetProperty(ref _reportUrl, value ?? string.Empty))
                OnPropertyChanged(nameof(IsReportUrlEmpty));
        }
    }

    public bool IsReportUrlEmpty => string.IsNullOrWhiteSpace(_reportUrl);

    public string ReportStatus
    {
        get => _reportStatus;
        private set => SetProperty(ref _reportStatus, value);
    }

    public string CheckUrl
    {
        get => _checkUrl;
        set => SetProperty(ref _checkUrl, value ?? string.Empty);
    }

    public string CheckStatus
    {
        get => _checkStatus;
        private set => SetProperty(ref _checkStatus, value);
    }

    public string LogText
    {
        get => _logText;
        private set => SetProperty(ref _logText, value);
    }

    public string UpdateStateText
    {
        get => _updateStateText;
        private set => SetProperty(ref _updateStateText, value);
    }

    public double UpdateProgress
    {
        get => _updateProgress;
        private set => SetProperty(ref _updateProgress, value);
    }

    public bool IsUpdateProgressVisible
    {
        get => _isUpdateProgressVisible;
        private set => SetProperty(ref _isUpdateProgressVisible, value);
    }

    /// <summary>Resolves the profile, refreshes status/logs and runs the startup sequence once.</summary>
    public async Task InitializeAsync()
    {
        if (_initialized) return;
        _initialized = true;

        ResolveProfile();
        UpdateStatus();
        RefreshLogs();
        RefreshEnrollmentStatus();
        await ProcessPendingJoinAsync();
        await CheckTlsAsync();
        await CheckProfileUpdateAsync();

        if (string.Equals(Environment.GetEnvironmentVariable("KK_CLIENT_NO_REFRESH"), "1", StringComparison.Ordinal))
            return;

        await Task.Delay(1500);
        if (_settings.AutoStartCore && _profilePath is not null && !_core.GetStatus(_settings.ProxyPort).Running)
            await ConnectAsync();

        await Task.Delay(1500);
        if (_settings.SystemProxy && !_core.GetStatus(_settings.ProxyPort).Running)
        {
            UpdateStateText = "проверка после подключения";
            return;
        }

        await CheckUpdateAsync();
    }

    /// <summary>Periodic refresh invoked by the window timer.</summary>
    public async Task TickAsync()
    {
        UpdateStatus();
        RefreshLogs();
        if (++_ticks % 4 == 0) await PollEnrollmentAsync();
        if (_ticks % 20 == 1) await CheckTlsAsync();
        if (DateTimeOffset.UtcNow - _lastProfileCheck >= TimeSpan.FromHours(1))
            await CheckProfileUpdateAsync();
    }

    /// <summary>Applies a pending kiberkit://enroll link (first launch or second-instance signal).</summary>
    public async Task<bool> ProcessPendingJoinAsync()
    {
        var path = Path.Combine(_root, "data", "pending-join.txt");
        if (!File.Exists(path)) return false;
        string link;
        try
        {
            link = File.ReadAllText(path, Encoding.UTF8).Trim();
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
            if (string.IsNullOrWhiteSpace(EnrollName)) EnrollName = Environment.MachineName.ToLowerInvariant();
            var message = "Сервер выбран: " + data.Server.AbsoluteUri.TrimEnd('/') +
                          (data.Pin.Length > 0 ? " · сертификат закреплён" : string.Empty);
            EnrollStatus = message;
            StatusLine = message;
            ActivePage = "profile";
            if (!_isEnrollCardOpen)
            {
                _isEnrollCardOpen = true;
                OnPropertyChanged(nameof(IsEnrollCardOpen));
                OnPropertyChanged(nameof(EnrollHeader));
            }
            await Task.CompletedTask;
            return true;
        }
        catch (Exception ex)
        {
            EnrollStatus = "Ссылка kiberkit://: " + ex.Message;
            return false;
        }
    }

    /// <summary>Checks the server certificate generation and switches URL/pin after rotation.</summary>
    private async Task CheckTlsAsync()
    {
        if (_tlsChecking) return;
        var profile = _settings.Profile;
        if (_profilePath is not null)
        {
            var configDir = Path.GetDirectoryName(Path.GetDirectoryName(_profilePath));
            if (!string.IsNullOrEmpty(configDir)) profile = Path.GetFileName(configDir);
        }
        if (string.IsNullOrWhiteSpace(profile)) return;
        var tokenPath = Path.Combine(_root, "configs", profile, "device-token.txt");
        if (!File.Exists(tokenPath)) return;
        _tlsChecking = true;
        try
        {
            var token = (await File.ReadAllTextAsync(tokenPath, Encoding.UTF8)).Trim();
            if (token.Length == 0) return;
            var outcome = await ServerTlsSync.CheckinAsync(
                _root, profile, token, Environment.GetEnvironmentVariable("KK_ENROLL_SERVER"));
            if (outcome.Changed)
            {
                _enrollment = CreateEnrollmentClient();
                StatusLine = "Сертификат сервера обновлён: " + outcome.ServerUrl;
                EnrollStatus = "Сертификат сервера обновлён";
            }
        }
        catch (Exception)
        {
            // Keep working on the current certificate when the server is unreachable.
        }
        finally
        {
            _tlsChecking = false;
        }
    }

    /// <summary>Checks the server for a newer profile at most once per hour and applies it.</summary>
    private async Task CheckProfileUpdateAsync()
    {
        if (_profileChecking) return;
        _profileChecking = true;
        _lastProfileCheck = DateTimeOffset.UtcNow;
        try
        {
            if (_profilePath is null) return;
            var profileDir = Path.GetDirectoryName(_profilePath);
            var clientDir = profileDir is null ? null : Path.GetDirectoryName(profileDir);
            if (string.IsNullOrEmpty(clientDir)) return;
            var tokenPath = Path.Combine(clientDir, "device-token.txt");
            if (!File.Exists(tokenPath)) return;
            var token = (await File.ReadAllTextAsync(tokenPath, Encoding.UTF8)).Trim();
            if (token.Length == 0) return;
            var profileName = Path.GetFileName(clientDir);
            var result = await ProfileSync.CheckAndApplyAsync(
                _root, profileName, _profilePath, token, Environment.GetEnvironmentVariable("KK_ENROLL_SERVER"));
            if (!result.Updated) return;
            StatusLine = "профиль обновлён";
            if (_core.GetStatus(_settings.ProxyPort).Running)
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

    public void ShowPage(string page)
    {
        if (string.IsNullOrWhiteSpace(page)) return;
        ActivePage = page;
    }

    public void Disconnect()
    {
        try
        {
            _core.Stop(Path.Combine(_root, "core"));
            _proxy.Reset(_settings.ProxyPort);
            StatusLine = string.Empty;
        }
        catch (Exception ex)
        {
            StatusLine = "error: " + ex.Message;
        }

        UpdateStatus();
        RefreshLogs();
    }

    private static string CardHeader(bool open, string title) => (open ? "[-] " : "[+] ") + title;

    private void HandleCommandError(Exception ex)
    {
        StatusLine = "error: " + ex.Message;
    }

    private void ToggleCard(string key)
    {
        switch (key)
        {
            case "connect":
                SetProperty(ref _isConnectCardOpen, !_isConnectCardOpen, nameof(IsConnectCardOpen));
                OnPropertyChanged(nameof(ConnectHeader));
                break;
            case "autostart":
                SetProperty(ref _isAutostartCardOpen, !_isAutostartCardOpen, nameof(IsAutostartCardOpen));
                OnPropertyChanged(nameof(AutostartHeader));
                break;
            case "settings":
                SetProperty(ref _isSettingsCardOpen, !_isSettingsCardOpen, nameof(IsSettingsCardOpen));
                OnPropertyChanged(nameof(SettingsHeader));
                break;
            case "update":
                SetProperty(ref _isUpdateCardOpen, !_isUpdateCardOpen, nameof(IsUpdateCardOpen));
                OnPropertyChanged(nameof(UpdateHeader));
                break;
            case "enroll":
                SetProperty(ref _isEnrollCardOpen, !_isEnrollCardOpen, nameof(IsEnrollCardOpen));
                OnPropertyChanged(nameof(EnrollHeader));
                break;
            case "report":
                SetProperty(ref _isReportCardOpen, !_isReportCardOpen, nameof(IsReportCardOpen));
                OnPropertyChanged(nameof(ReportHeader));
                break;
        }
    }

    private EnrollmentClient CreateEnrollmentClient()
    {
        var connection = ClientControlUrl.Resolve(
            Environment.GetEnvironmentVariable("KK_ENROLL_SERVER"), _root, _settings.Profile);
        return EnrollmentClient.CreatePinned(connection.BaseUri, connection.Pin);
    }

    private Task ImportTransferAsync()
    {
        try
        {
            var dialog = new Microsoft.Win32.OpenFileDialog
            {
                Title = "Импорт пакета переноса",
                Filter = "Пакет переноса (*.json)|*.json|Все файлы (*.*)|*.*",
                CheckFileExists = true,
                Multiselect = false,
            };
            if (dialog.ShowDialog() != true) return Task.CompletedTask;
            if (_isCoreRunning)
            {
                StatusLine = "сначала отключите VPN — импорт заменит профиль";
                return Task.CompletedTask;
            }

            var result = ClientTransferImporter.ImportFile(_root, dialog.FileName);
            var reloaded = _settingsStore.Load();
            _settings.Profile = reloaded.Profile;
            _settings.SystemProxy = reloaded.SystemProxy;
            SystemProxy = reloaded.SystemProxy;
            ResolveProfile();
            UpdateStatus();
            EnrollStatus = "перенос импортирован: " + result.Name;
            var target = string.IsNullOrWhiteSpace(result.TargetServer) ? string.Empty : " → " + result.TargetServer;
            var slot = result.Slot is null ? string.Empty : $", слот {result.Slot}";
            var ip = string.IsNullOrWhiteSpace(result.Ip) ? string.Empty : $", {result.Ip}";
            StatusLine = $"пакет переноса применён: {result.Name}{target}{slot}{ip}";
        }
        catch (Exception ex)
        {
            StatusLine = "ошибка импорта переноса: " + ex.Message;
        }
        return Task.CompletedTask;
    }

    private void ResolveProfile()
    {
        _profilePath = null;
        ProfileName = "не найден";

        var directory = Path.Combine(_root, "configs");
        if (!Directory.Exists(directory))
        {
            StatusLine = "нет папки configs: " + directory;
            return;
        }

        var files = Directory.GetFiles(directory, "*.yaml", SearchOption.AllDirectories)
            .Where(path => path.Contains(Path.DirectorySeparatorChar + "profiles" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (files.Length == 0) return;

        _profilePath = files.FirstOrDefault(path =>
            string.Equals(Path.GetFileNameWithoutExtension(path), _settings.Profile, StringComparison.OrdinalIgnoreCase)) ?? files[0];
        ProfileName = Path.GetFileNameWithoutExtension(_profilePath);
        _enrollment = CreateEnrollmentClient();
    }

    private void ReloadProfile()
    {
        try
        {
            var reloaded = _settingsStore.Load();
            _settings.Profile = reloaded.Profile;
            _settings.SystemProxy = reloaded.SystemProxy;
            _settings.AutoStartCore = reloaded.AutoStartCore;
            _settings.ProxyPort = reloaded.ProxyPort;
            _settings.DnsPort = reloaded.DnsPort;
            _settings.ApiPort = reloaded.ApiPort;
            _settings.Mode = reloaded.Mode;

            ProxyPortText = reloaded.ProxyPort.ToString();
            DnsPortText = reloaded.DnsPort.ToString();
            ApiPortText = reloaded.ApiPort.ToString();
            SystemProxy = reloaded.SystemProxy;

            ResolveProfile();
            StatusLine = _profilePath is null ? "профиль не найден" : "профиль: " + Path.GetFileNameWithoutExtension(_profilePath);
        }
        catch (Exception ex)
        {
            StatusLine = "error: " + ex.Message;
        }

        UpdateStatus();
    }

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

            StatusLine = built.DnsListenFound
                ? $"подключено: v{result.Version}, pid {result.Pid}"
                : $"подключено: v{result.Version}, pid {result.Pid} (dns.listen не найден)";
        }
        catch (Exception ex)
        {
            StatusLine = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
            UpdateStatus();
            RefreshLogs();
        }
    }

    private bool TryApplySettings()
    {
        if (!TryReadPort(ProxyPortText, "proxy", out var proxyPort) ||
            !TryReadPort(DnsPortText, "dns", out var dnsPort) ||
            !TryReadPort(ApiPortText, "api", out var apiPort))
        {
            return false;
        }

        _settings.ProxyPort = proxyPort;
        _settings.DnsPort = dnsPort;
        _settings.ApiPort = apiPort;
        _settings.SystemProxy = SystemProxy;
        _settingsStore.Save(_settings);
        UpdateStatus();
        return true;
    }

    private bool TryReadPort(string text, string name, out int port)
    {
        if (int.TryParse((text ?? string.Empty).Trim(), out port) && port is >= 1 and <= 65535) return true;
        StatusLine = $"порт {name} должен быть числом 1..65535";
        return false;
    }

    private async Task SaveSettingsAsync()
    {
        try
        {
            if (TryApplySettings()) StatusLine = "настройки сохранены";
        }
        catch (Exception ex)
        {
            StatusLine = "error: " + ex.Message;
        }

        await Task.CompletedTask;
    }

    private void SetBusy(bool busy, string? message = null)
    {
        SetProperty(ref _busy, busy, nameof(IsBusy));
        if (message is not null) StatusLine = message;
        UpdateStatus();
    }

    private void RaiseCommandStates()
    {
        ConnectCommand.RaiseCanExecuteChanged();
        DisconnectCommand.RaiseCanExecuteChanged();
        ReloadProfileCommand.RaiseCanExecuteChanged();
        EnrollCommand.RaiseCanExecuteChanged();
        CheckUpdateCommand.RaiseCanExecuteChanged();
        ApplyUpdateCommand.RaiseCanExecuteChanged();
    }

    private void UpdateStatus()
    {
        var status = _core.GetStatus(_settings.ProxyPort);
        IsCoreRunning = status.Running;
        ConnectionStatus = status.Running ? "Подключено" : _busy ? "Выполняется..." : "Отключено";
        CoreState = status.Running ? "работает" : "остановлено";
        TrayText = $"Kiberkit — {(status.Running ? "connected" : "stopped")}";
        RaiseCommandStates();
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

        LogText = lines.Count == 0 ? "лог пуст" : string.Join("\n", lines);
    }

    private async Task EnrollAsync()
    {
        if (_busy) return;

        var name = (EnrollName ?? string.Empty).Trim();
        if (!Regex.IsMatch(name, "^[A-Za-z0-9_-]{1,40}$"))
        {
            EnrollStatus = "имя: латиница, цифры, - и _, до 40 символов";
            return;
        }

        try
        {
            SetBusy(true, "отправка заявки...");
            var state = _enrollmentState.Load();
            if (state is { Status: "approved" } && _profilePath is not null)
            {
                EnrollStatus = "профиль уже установлен: " + Path.GetFileNameWithoutExtension(_profilePath);
                return;
            }

            var (privateKey, publicKey) = WireGuardKeys.Generate();
            var keyPath = Path.Combine(_root, "data", "wg-private.key");
            Directory.CreateDirectory(Path.GetDirectoryName(keyPath)!);
            var backupPath = keyPath + ".bak";
            if (File.Exists(keyPath)) File.Copy(keyPath, backupPath, overwrite: true);
            else if (File.Exists(backupPath)) File.Delete(backupPath);
            File.WriteAllText(keyPath, privateKey, Encoding.ASCII);
            LocalKeyProtector.Protect(keyPath);

            try
            {
                var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
                await service.StartAsync(name, Environment.MachineName, publicKey, Environment.OSVersion.VersionString, CurrentVersion);
                if (File.Exists(backupPath)) File.Delete(backupPath);
                EnrollStatus = "заявка отправлена, ждём одобрения";
            }
            catch
            {
                if (File.Exists(backupPath)) File.Move(backupPath, keyPath, overwrite: true);
                throw;
            }
        }
        catch (Exception ex)
        {
            EnrollStatus = "error: " + ex.Message;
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
        if (string.Equals(state.Status, "rejected", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(state.Status, "expired", StringComparison.OrdinalIgnoreCase)) return;

        _polling = true;
        try
        {
            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            var result = await service.PollAsync();
            if (result.Installed && result.Install is not null)
            {
                _settings.Profile = result.Install.Name;
                _settings.SystemProxy = true;
                SystemProxy = true;
                EnrollStatus = "профиль установлен: " + result.Install.Name;
                ResolveProfile();
                UpdateStatus();
                StatusLine = "профиль: " + result.Install.Name;
            }
            else
            {
                EnrollStatus = result.Status.ToLowerInvariant() switch
                {
                    "rejected" => "заявка отклонена",
                    "expired" => "заявка истекла",
                    _ => "ожидает одобрения",
                };
            }
        }
        catch (Exception ex)
        {
            EnrollStatus = "ошибка опроса: " + ex.Message;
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
            EnrollStatus = "заявка не отправлена";
            return;
        }

        EnrollName = state.Name;
        EnrollStatus = state.Status switch
        {
            "approved" => "одобрено: " + state.Name,
            "rejected" => "заявка отклонена",
            "expired" => "заявка истекла",
            _ => "ожидает одобрения: " + state.Name,
        };
    }

    private async Task CheckUpdateAsync()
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
                UpdateStateText = "доступно " + manifest.Version;
            }
            else
            {
                _pendingUpdate = null;
                UpdateStateText = "обновлений нет";
            }
        }
        catch (Exception ex)
        {
            _pendingUpdate = null;
            UpdateStateText = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private async Task ApplyUpdateAsync()
    {
        if (_pendingUpdate is null || _updateService is null) return;

        try
        {
            SetBusy(true, "скачивание обновления...");
            var zip = Path.Combine(Path.GetTempPath(), "kk-update", $"wpf-{_pendingUpdate.Version}.zip");
            IsUpdateProgressVisible = true;
            UpdateProgress = 0;
            var progress = new Progress<double>(value =>
            {
                UpdateProgress = value;
                UpdateStateText = $"скачивание {value:P0}";
            });
            await _updateService.DownloadAsync(_pendingUpdate, zip, progress);
            IsUpdateProgressVisible = false;
            Disconnect();

            _updateLauncher.Launch(zip);
            ExitRequested?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception ex)
        {
            IsUpdateProgressVisible = false;
            UpdateStateText = "error: " + ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private string? FindCoreExe() => MihomoLocator.Find(_root, AppContext.BaseDirectory);

    private async Task RunDiagnosticsAsync()
    {
        if (_busy) return;
        await RunCheckAsync(proxyMode: true);
    }

    private async Task RunCheckAsync(bool proxyMode)
    {
        var text = (CheckUrl ?? string.Empty).Trim();
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            CheckStatus = "нужен http(s) URL";
            return;
        }

        CheckStatus = "проверка...";
        try
        {
            using var handler = proxyMode
                ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{_settings.ProxyPort}"), UseProxy = true }
                : new HttpClientHandler { UseProxy = false };
            using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(15) };

            var probe = await HttpProbe.ProbeAsync(client, uri);
            Checks.Insert(0, new CheckRow(uri.ToString(), proxyMode ? "proxy" : "direct", probe.Http, probe.Time, probe.Error ?? string.Empty));
            CheckStatus = $"{(proxyMode ? "proxy" : "direct")}: HTTP {probe.Http}  {probe.Time:0.000}s";
        }
        catch (Exception ex)
        {
            CheckStatus = "error: " + ex.Message;
        }
    }

    private async Task ReportAsync()
    {
        var url = (ReportUrl ?? string.Empty).Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            ReportStatus = "введите ссылку http(s)";
            return;
        }

        var profile = _profilePath is not null
            ? Path.GetFileNameWithoutExtension(_profilePath)
            : _settings.Profile;
        var tokenPath = Path.Combine(_root, "configs", profile, "device-token.txt");
        if (!File.Exists(tokenPath))
        {
            ReportStatus = "нет токена устройства (сначала регистрация)";
            return;
        }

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

            ReportStatus = string.IsNullOrWhiteSpace(ack.Result)
                ? "ссылка отправлена"
                : "отправлено · " + ack.Result + note;
            ReportUrl = string.Empty;
        }
        catch (Exception ex)
        {
            ReportStatus = "error: " + ex.Message;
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

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;

        try
        {
            _core.Dispose();
        }
        catch (Exception)
        {
        }

        try
        {
            _proxy.Reset(_settings.ProxyPort);
        }
        catch (Exception)
        {
        }

        _enrollmentHttp.Dispose();
    }
}
