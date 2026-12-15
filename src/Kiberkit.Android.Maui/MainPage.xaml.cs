using System.Collections.ObjectModel;
using System.Text.RegularExpressions;
using Android.Content;
using Android.Content.PM;
using Android.OS;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Update;
using Kiberkit.Core.WireGuard;

namespace Kiberkit.Android.Maui;

public partial class MainPage : ContentPage
{
    private readonly string _root;
    private readonly string _privateKeyPath;
    private readonly EnrollmentClient _enrollment;
    private readonly EnrollmentStateStore _enrollmentState;
    private readonly ProfileInstaller _installer;

    private (string Profile, string Key, WireGuardPeerConfig Peer)? _pendingConnect;
    private string? _installedProfile;
    private bool _busy;
    private bool _updating;
    private CancellationTokenSource? _statePoll;
    private UpdateService? _updateService;
    private UpdateManifest? _pendingUpdate;
    private readonly ObservableCollection<AppItem> _apps = new();
    private bool _loadingAutostart;
    private static readonly string[] AlwaysListed =
    [
        "com.yandex.browser",
        "com.yandex.browser.lite",
        "com.yandex.browser.beta",
        "com.yandex.browser.alpha",
    ];

    private const string UpdateManifestUrl =
        "https://kiberkit.duckdns.org/mini/updates/android/latest.json";

    public MainPage()
    {
        InitializeComponent();
        VersionLabel.Text = "v" + AppInfo.Current.VersionString;
        BindableLayout.SetItemsSource(AppsList, _apps);

        _root = Platform.AppContext.FilesDir!.AbsolutePath;
        _privateKeyPath = Path.Combine(_root, "data", "wg-private.key");
        _enrollment = new EnrollmentClient(new HttpClient { Timeout = TimeSpan.FromSeconds(30) });
        _enrollmentState = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        _installer = new ProfileInstaller(_root);

        EnrollNameEntry.Text = DefaultClientName();
        _loadingAutostart = true;
        AutostartSwitch.IsToggled = AppSettings.Autostart;
        _loadingAutostart = false;
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object? sender, EventArgs e)
    {
        if (!string.IsNullOrWhiteSpace(MainActivity.AutoEnroll))
        {
            var name = MainActivity.AutoEnroll;
            MainActivity.AutoEnroll = null;
            await StartEnrollmentAsync(name, autoConnect: true);
            return;
        }

        RefreshEnrollmentStatus();

        if (MainActivity.AutoStart)
        {
            MainActivity.AutoStart = false;
            await ConnectAsync();
            return;
        }

        var state = _enrollmentState.Load();
        if (state is not null && !string.Equals(state.Status, "approved", StringComparison.OrdinalIgnoreCase))
            _ = PollLoopAsync(autoConnect: false);
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (_apps.Count == 0) LoadApps();
        if (_updating)
        {
            _updating = false;
            UpdateProgress.IsVisible = false;
            UpdateProgress.Progress = 0;
            UpdateStatusLabel.Text = "";
            ApplyUpdateButton.IsEnabled = _pendingUpdate is not null;
        }
        _statePoll?.Cancel();
        var cts = new CancellationTokenSource();
        _statePoll = cts;
        _ = PollVpnStateAsync(cts.Token);
    }

    protected override void OnDisappearing()
    {
        _statePoll?.Cancel();
        base.OnDisappearing();
    }

    private void Header_Tapped(object? sender, TappedEventArgs e)
    {
        if (sender is not Grid { ClassId: string key }) return;
        var (body, label, title) = key switch
        {
            "settings" => (BodySettings, HdrSettingsLabel, "НАСТРОЙКИ"),
            "enroll" => (BodyEnroll, HdrEnrollLabel, "РЕГИСТРАЦИЯ НА СЕРВЕРЕ"),
            "update" => (BodyUpdate, HdrUpdateLabel, "ОБНОВЛЕНИЕ"),
            "apps" => (BodyApps, HdrAppsLabel, "ПРИЛОЖЕНИЯ ЧЕРЕЗ VPN"),
            _ => ((VerticalStackLayout?)null, (Label?)null, string.Empty),
        };
        if (body is null || label is null) return;

        var open = !body.IsVisible;
        body.IsVisible = open;
        label.Text = (open ? "[-]   " : "[+]   ") + title;
    }

    private async void Power_Tapped(object? sender, TappedEventArgs e)
    {
        var state = KkVpnService.CurrentState;
        if (state.StartsWith("starting", StringComparison.OrdinalIgnoreCase)) return;
        if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase))
            Disconnect();
        else
            await ConnectAsync();
    }

    private void SetPowerVisual(string color, string hint)
    {
        var c = Color.FromArgb(color);
        PowerRing.Stroke = c;
        PowerIcon.Fill = c;
        PowerHintLabel.Text = hint;
    }

    private void OpenVpnSettings_Clicked(object? sender, EventArgs e)
    {
        var intent = new Intent(global::Android.Provider.Settings.ActionVpnSettings);
        intent.AddFlags(ActivityFlags.NewTask);
        Platform.AppContext.StartActivity(intent);
    }

    private void Autostart_Toggled(object? sender, ToggledEventArgs e)
    {
        if (_loadingAutostart) return;
        AppSettings.Autostart = e.Value;
    }

    private void OpenAutostartSettings_Clicked(object? sender, EventArgs e)
    {
        var context = Platform.AppContext;
        try
        {
            var intent = new Intent();
            intent.SetComponent(new ComponentName("com.miui.securitycenter",
                "com.miui.permcenter.autostart.AutoStartManagementActivity"));
            intent.AddFlags(ActivityFlags.NewTask);
            context.StartActivity(intent);
            return;
        }
        catch (Exception)
        {
        }

        try
        {
            var details = new Intent(global::Android.Provider.Settings.ActionApplicationDetailsSettings);
            details.SetData(global::Android.Net.Uri.Parse("package:" + context.PackageName));
            details.AddFlags(ActivityFlags.NewTask);
            context.StartActivity(details);
        }
        catch (Exception)
        {
        }
    }

    private async void Report_Clicked(object? sender, EventArgs e)
    {
        var url = ReportUrlEntry.Text?.Trim();
        if (string.IsNullOrEmpty(url) ||
            !Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            ReportStatusLabel.Text = "введите ссылку http(s)";
            return;
        }

        var profilePath = FindProfilePath();
        var tokenPath = profilePath is null
            ? null
            : Path.Combine(Path.GetDirectoryName(profilePath)!, "device-token.txt");
        if (tokenPath is null || !File.Exists(tokenPath))
        {
            ReportStatusLabel.Text = "нет токена устройства (сначала регистрация)";
            return;
        }

        ReportButton.IsEnabled = false;
        try
        {
            var token = (await File.ReadAllTextAsync(tokenPath)).Trim();
            var ack = await _enrollment.SendReportAsync(token, new DiagnosticReport
            {
                Url = url,
                Route = "client-link",
                ClientVersion = AppInfo.Current.VersionString,
            });
            ReportStatusLabel.Text = string.IsNullOrWhiteSpace(ack.Result)
                ? "ссылка отправлена"
                : "отправлено · " + ack.Result;
            ReportUrlEntry.Text = "";
        }
        catch (Exception ex)
        {
            ReportStatusLabel.Text = "error: " + ex.Message;
        }
        finally
        {
            ReportButton.IsEnabled = true;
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
        var state = KkVpnService.CurrentState;
        if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                StatusLabel.Text = "Подключено";
                StatusDot.Color = Color.FromArgb("#30D158");
                SetPowerVisual("#30D158", "нажмите, чтобы отключить");
            });
        }
        else if (state.StartsWith("starting", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                StatusLabel.Text = "Подключение...";
                StatusDot.Color = Color.FromArgb("#FF9F0A");
                SetPowerVisual("#FF9F0A", "подключение...");
            });
        }
        else if (state.StartsWith("stopped", StringComparison.OrdinalIgnoreCase))
        {
            MainThread.BeginInvokeOnMainThread(() =>
            {
                var empty = VpnAllowlist.LoadEffective().Count == 0;
                if (empty)
                    StatusLabel.Text = "нет приложений";
                else if (StatusLabel.Text is "Подключено" or "Подключение..." or "Отключено" or "нет приложений")
                    StatusLabel.Text = "Отключено";
                StatusDot.Color = Color.FromArgb("#FF3B30");
                SetPowerVisual("#007AFF", empty
                    ? "отметьте приложения — трафик напрямую"
                    : "нажмите, чтобы подключить");
            });
        }
    }

    private async void Enroll_Clicked(object? sender, EventArgs e) =>
        await StartEnrollmentAsync(EnrollNameEntry.Text?.Trim(), autoConnect: false);

    private async void Poll_Clicked(object? sender, EventArgs e) => await PollOnceAsync(autoConnect: false);

    private async Task StartEnrollmentAsync(string? name, bool autoConnect)
    {
        if (_busy) return;
        if (string.IsNullOrWhiteSpace(name) || !Regex.IsMatch(name, "^[A-Za-z0-9_-]{1,40}$"))
        {
            EnrollStatusLabel.Text = "имя: латиница, цифры, - и _, до 40";
            return;
        }

        _busy = true;
        try
        {
            EnrollStatusLabel.Text = "ключ и заявка...";
            var (privateKey, publicKey) = WireGuardKeys.Generate();
            Directory.CreateDirectory(Path.GetDirectoryName(_privateKeyPath)!);
            await File.WriteAllTextAsync(_privateKeyPath, privateKey);

            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            var machine = $"{Build.Manufacturer}-{Build.Model}-{Build.Id}";
            await service.StartAsync(name, machine, publicKey, "Android " + Build.VERSION.Release, "0.4.0");
            EnrollStatusLabel.Text = "заявка отправлена, ждём одобрения";
            _ = PollLoopAsync(autoConnect);
        }
        catch (Exception ex)
        {
            EnrollStatusLabel.Text = "error: " + ex.Message;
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

        EnrollStatusLabel.Text = "одобрение не получено";
    }

    private async Task<bool> PollOnceAsync(bool autoConnect)
    {
        var state = _enrollmentState.Load();
        if (state is null) return false;

        try
        {
            var service = new EnrollmentService(_enrollment, _enrollmentState, _installer);
            var result = await service.PollAsync();
            if (!result.Installed || result.Install is null) return false;

            _installedProfile = result.Install.YamlPath;
            EnrollStatusLabel.Text = "профиль установлен: " + result.Install.Name;
            if (autoConnect) await ConnectAsync();
            return true;
        }
        catch (Exception ex)
        {
            EnrollStatusLabel.Text = "ошибка опроса: " + ex.Message;
            return false;
        }
    }

    private void RefreshEnrollmentStatus()
    {
        var state = _enrollmentState.Load();
        if (state is null)
        {
            EnrollStatusLabel.Text = "заявка не отправлена";
            return;
        }

        EnrollNameEntry.Text = state.Name;
        EnrollStatusLabel.Text = string.Equals(state.Status, "approved", StringComparison.OrdinalIgnoreCase)
            ? "одобрено: " + state.Name
            : "ожидает одобрения: " + state.Name;
    }

    private async Task ConnectAsync()
    {
        try
        {
            if (VpnAllowlist.LoadEffective().Count == 0)
            {
                StatusLabel.Text = "нет приложений";
                StatusDot.Color = Color.FromArgb("#FF3B30");
                SetPowerVisual("#007AFF", "отметьте приложения — трафик напрямую");
                return;
            }

            var profilePath = FindProfilePath();
            var keyPath = File.Exists(_privateKeyPath) ? _privateKeyPath : FindKeyPath();
            if (profilePath is null || keyPath is null)
            {
                StatusLabel.Text = "нет профиля или ключа (сначала регистрация)";
                return;
            }

            var profile = await File.ReadAllTextAsync(profilePath);
            var key = (await File.ReadAllTextAsync(keyPath)).Trim();
            var peer = WireGuardUapi.ParseProfile(profile);

            var prepare = global::Android.Net.VpnService.Prepare(Platform.AppContext);
            if (prepare is not null)
            {
                _pendingConnect = (profile, key, peer);
                MainActivity.VpnConsent = consent => MainThread.BeginInvokeOnMainThread(() =>
                {
                    if (consent && _pendingConnect is { } pending) StartService(pending.Profile, pending.Key, pending.Peer);
                    else StatusLabel.Text = "VPN не разрешён";
                });
                Platform.CurrentActivity?.StartActivityForResult(prepare, KkVpnService.ConsentRequestCode);
                StatusLabel.Text = "подтвердите VPN";
                return;
            }

            StartService(profile, key, peer);
        }
        catch (Exception ex)
        {
            StatusLabel.Text = "error: " + ex.Message;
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

        var external = Platform.AppContext.GetExternalFilesDir(null)?.AbsolutePath;
        if (external is not null)
        {
            var path = Path.Combine(external, "vpn-profile.yaml");
            if (File.Exists(path)) return path;
        }

        return null;
    }

    private string? FindKeyPath()
    {
        var external = Platform.AppContext.GetExternalFilesDir(null)?.AbsolutePath;
        if (external is not null)
        {
            var path = Path.Combine(external, "wg-private.key");
            if (File.Exists(path)) return path;
        }

        return null;
    }

    private void StartService(string profile, string key, WireGuardPeerConfig peer)
    {
        var context = Platform.AppContext;
        var intent = new global::Android.Content.Intent(context, typeof(KkVpnService));
        intent.SetAction(KkVpnService.ActionStart);
        intent.PutExtra(KkVpnService.ExtraProfile, profile);
        intent.PutExtra(KkVpnService.ExtraKey, key);
        intent.PutExtra(KkVpnService.ExtraAddress, peer.AddressCidr);
        intent.PutExtra(KkVpnService.ExtraMtu, peer.Mtu);

        if (Build.VERSION.SdkInt >= BuildVersionCodes.O) context.StartForegroundService(intent);
        else context.StartService(intent);

        StatusLabel.Text = "VPN запускается";
        _ = WaitForMihomoAsync();
    }

    private void Disconnect()
    {
        var context = Platform.AppContext;
        var intent = new global::Android.Content.Intent(context, typeof(KkVpnService));
        intent.SetAction(KkVpnService.ActionStop);
        context.StartService(intent);
        context.StopService(new global::Android.Content.Intent(context, typeof(KkVpnService)));
        StatusLabel.Text = "Отключено";
        StatusDot.Color = Color.FromArgb("#FF3B30");
        SetPowerVisual("#007AFF", "нажмите, чтобы подключить");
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
                        global::Android.Util.Log.Info("KiberkitVpn", "state: " + state);
                        MainThread.BeginInvokeOnMainThread(() =>
                        {
                            StatusLabel.Text = "Подключено";
                        });
                        return;
                    }
                }
            }
            catch (Exception)
            {
            }

            await Task.Delay(1000);
        }

        MainThread.BeginInvokeOnMainThread(() => StatusLabel.Text = "VPN не ответил");
    }

    private async void CheckUpdate_Click(object? sender, EventArgs e)
    {
        try
        {
            UpdateStatusLabel.Text = "проверка...";
            _updateService = new UpdateService(
                new HttpClient { Timeout = TimeSpan.FromSeconds(30) },
                new Uri(UpdateManifestUrl));
            var manifest = await _updateService.FetchManifestAsync();
            if (UpdateService.CompareVersions(AppInfo.Current.VersionString, manifest.Version) > 0)
            {
                _pendingUpdate = manifest;
                UpdateStatusLabel.Text = "доступно " + manifest.Version;
                ApplyUpdateButton.IsEnabled = true;
            }
            else
            {
                _pendingUpdate = null;
                UpdateStatusLabel.Text = "обновлений нет";
                ApplyUpdateButton.IsEnabled = false;
            }
        }
        catch (Exception ex)
        {
            UpdateStatusLabel.Text = "error: " + ex.Message;
        }
    }

    private async void ApplyUpdate_Click(object? sender, EventArgs e)
    {
        if (_updating) return;
        if (_pendingUpdate is null || _updateService is null) return;
        _updating = true;
        ApplyUpdateButton.IsEnabled = false;

        var context = Platform.AppContext;
        try
        {
            if (Build.VERSION.SdkInt >= BuildVersionCodes.O &&
                !context.PackageManager!.CanRequestPackageInstalls())
            {
                UpdateStatusLabel.Text = "разрешите установку из Kiberkit";
                var settings = new Intent(global::Android.Provider.Settings.ActionManageUnknownAppSources);
                settings.SetData(global::Android.Net.Uri.Parse("package:" + context.PackageName));
                settings.AddFlags(ActivityFlags.NewTask);
                context.StartActivity(settings);
                _updating = false;
                ApplyUpdateButton.IsEnabled = true;
                return;
            }

            UpdateStatusLabel.Text = "скачивание...";
            UpdateProgress.IsVisible = true;
            UpdateProgress.Progress = 0;
            var progress = new Progress<double>(value => MainThread.BeginInvokeOnMainThread(() =>
            {
                UpdateProgress.Progress = value;
                UpdateStatusLabel.Text = $"скачивание {value:P0}";
            }));
            var cache = context.CacheDir!.AbsolutePath;
            foreach (var old in Directory.GetFiles(cache, "kiberkit-update*.apk"))
            {
                try { File.Delete(old); } catch (Exception) { }
            }
            var apk = Path.Combine(cache, $"kiberkit-update-{DateTime.Now:yyyyMMddHHmmss}.apk");
            await _updateService.DownloadAsync(_pendingUpdate, apk, progress);
            UpdateProgress.Progress = 1;
            UpdateStatusLabel.Text = "открываю установщик...";

            var uri = AndroidX.Core.Content.FileProvider.GetUriForFile(
                context,
                context.PackageName + ".fileprovider",
                new Java.IO.File(apk));
            var intent = new Intent(Intent.ActionView);
            intent.SetDataAndType(uri, "application/vnd.android.package-archive");
            intent.AddFlags(ActivityFlags.GrantReadUriPermission | ActivityFlags.NewTask);
            context.StartActivity(intent);
        }
        catch (Exception ex)
        {
            _updating = false;
            ApplyUpdateButton.IsEnabled = true;
            UpdateProgress.IsVisible = false;
            UpdateStatusLabel.Text = "error: " + ex.Message;
        }
    }

    private void LoadApps()
    {
        var manager = Platform.AppContext.PackageManager!;
        var self = Platform.AppContext.PackageName;
        var included = VpnAllowlist.Load();
        var flags = PackageInfoFlags.MetaData | PackageInfoFlags.MatchDisabledComponents;
        var installed = manager.GetInstalledApplications(flags).ToList();
        foreach (var package in AlwaysListed)
        {
            if (installed.Any(app => string.Equals(app.PackageName, package, StringComparison.Ordinal)))
                continue;
            try
            {
                var info = manager.GetApplicationInfo(package, flags);
                if (info is not null) installed.Add(info);
            }
            catch (Exception)
            {
            }
        }

        var apps = installed
            .Where(app => app.PackageName is not null
                          && app.PackageName != self
                          && (AlwaysListed.Contains(app.PackageName)
                              || manager.GetLaunchIntentForPackage(app.PackageName) is not null))
            .Select(app => new AppItem
            {
                Package = app.PackageName!,
                Label = manager.GetApplicationLabel(app)?.ToString() ?? app.PackageName!,
                Included = included.Contains(app.PackageName!),
            })
            .OrderBy(app => app.Label, StringComparer.CurrentCultureIgnoreCase);

        foreach (var app in apps) _apps.Add(app);
    }

    private void Included_Changed(object? sender, CheckedChangedEventArgs e)
    {
        if (sender is not CheckBox { BindingContext: AppItem item }) return;
        item.Included = e.Value;
        VpnAllowlist.Set(item.Package, e.Value);

        if (!e.Value && VpnAllowlist.LoadEffective().Count == 0)
        {
            var state = KkVpnService.CurrentState;
            if (state.StartsWith("connected", StringComparison.OrdinalIgnoreCase) ||
                state.StartsWith("starting", StringComparison.OrdinalIgnoreCase))
            {
                Disconnect();
                StatusLabel.Text = "нет приложений";
                SetPowerVisual("#007AFF", "VPN отключён: нет приложений");
            }
        }
    }

    private static string DefaultClientName()
    {
        var raw = Build.Model ?? "android";
        var name = Regex.Replace(raw.ToLowerInvariant(), "[^a-z0-9_-]", "");
        return string.IsNullOrEmpty(name) ? "android" : name;
    }
}

public sealed class AppItem
{
    public string Package { get; set; } = string.Empty;
    public string Label { get; set; } = string.Empty;
    public bool Included { get; set; }
}
