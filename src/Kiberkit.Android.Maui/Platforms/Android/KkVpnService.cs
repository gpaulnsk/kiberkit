using System.Net;
using System.Net.Http;
using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.Net;
using Android.OS;
using Java.Lang;
using Kiberkit.Core.Runtime;
using Exception = System.Exception;

namespace Kiberkit.Android.Maui;

[Service(Name = "org.kiberkit.client.KkVpnService", Permission = "android.permission.BIND_VPN_SERVICE", Exported = false)]
[IntentFilter(new[] { "android.net.VpnService" })]
public class KkVpnService : VpnService
{
    public const string ActionStart = "org.kiberkit.client.START";
    public const string ActionStop = "org.kiberkit.client.STOP";
    public const string ExtraProfile = "profile";
    public const string ExtraKey = "key";
    public const string ExtraAddress = "address";
    public const string ExtraMtu = "mtu";
    public const int ConsentRequestCode = 1001;

    private const string ChannelId = "kiberkit-vpn";
    private const int NotificationId = 1;
    private const long NetworkDebounceMs = 1500;
    private const long MinAutoRestartIntervalMs = 20_000;
    private const long WakeCheckThrottleMs = 5_000;

    // Start/stop commands are serialized by a generation counter: a cancelled
    // tunnel task can only clean up its own resources and never stops/publishes
    // state for a newer start that has already been requested.
    private readonly object _sync = new();
    private readonly SemaphoreSlim _tunnelGate = new(1, 1);
    private readonly SemaphoreSlim _recoverGate = new(1, 1);
    private CancellationTokenSource? _cts;
    private int _generation;
    private ParcelFileDescriptor? _descriptor;
    private (string Profile, string Key, string Address, int Mtu)? _params;
    private bool _stopping = true;
    private long _lastAutoRestartMs;
    private long _lastWakeCheckMs;
    private int _recoverySeq;
    private readonly HashSet<long> _physicalNetworks = new();
    private bool _networkChangedWhileActive;
    private ConnectivityManager? _connectivity;
    private KkNetworkCallback? _networkCallback;
    private KkScreenReceiver? _screenReceiver;

    public override void OnCreate()
    {
        base.OnCreate();
        if (Build.VERSION.SdkInt >= BuildVersionCodes.O)
        {
            var manager = (NotificationManager?)GetSystemService(NotificationService);
            manager?.CreateNotificationChannel(new NotificationChannel(ChannelId, "Kiberkit VPN", NotificationImportance.Low));
        }

        RegisterMonitoring();
    }

    public override StartCommandResult OnStartCommand(Intent? intent, StartCommandFlags flags, int startId)
    {
        if (intent?.Action == ActionStop)
        {
            lock (_sync) { _stopping = true; _recoverySeq++; }
            var stopGeneration = BeginStop();
            StopTunnel(stopGeneration);
            StopSelf();
            return StartCommandResult.NotSticky;
        }

        // A service started with startForegroundService must post a notification
        // before any early return, otherwise Android kills the app.
        StartForeground(NotificationId, BuildNotification("Подключение..."));

        var profile = intent?.GetStringExtra(ExtraProfile);
        var key = intent?.GetStringExtra(ExtraKey);
        var address = intent?.GetStringExtra(ExtraAddress);
        var mtu = intent?.GetIntExtra(ExtraMtu, 1280) ?? 1280;

        if (string.IsNullOrEmpty(profile) || string.IsNullOrEmpty(key) || string.IsNullOrEmpty(address))
        {
            var saved = LoadParams();
            if (saved is not { } stored)
            {
                global::Android.Util.Log.Error("KiberkitVpn", "no extras and no saved vpn params");
                StopForeground(StopForegroundFlags.Remove);
                StopSelf();
                return StartCommandResult.NotSticky;
            }

            profile = stored.Profile;
            key = stored.Key;
            address = stored.Address;
            mtu = stored.Mtu;
        }

        int generation;
        CancellationToken token;
        lock (_sync)
        {
            _stopping = false;
            _lastAutoRestartMs = 0;
            _cts?.Cancel();
            _cts = new CancellationTokenSource();
            token = _cts.Token;
            generation = ++_generation;
            _recoverySeq++;
            _params = (profile!, key!, address!, mtu);
        }

        PublishState("starting", generation);
        _ = Task.Run(() => RunTunnel(profile!, key!, address!, mtu, generation, token, autoRecovery: false, attempt: 0));
        return StartCommandResult.Sticky;
    }

    private bool IsCurrent(int generation, CancellationToken token)
    {
        if (token.IsCancellationRequested) return false;
        lock (_sync)
        {
            return generation == _generation;
        }
    }

    private void RunTunnel(string profile, string key, string address, int mtu, int generation, CancellationToken token, bool autoRecovery, int attempt)
    {
        _tunnelGate.Wait();
        try
        {
            if (!IsCurrent(generation, token))
            {
                return;
            }

            // Replacing the TUN descriptor requires stopping the previous core
            // and closing its fd (owned by mihomo after StartTun).
            StopCoreOnly();
            SaveParams(profile, key, address, mtu);

            var (ip, prefix) = SplitAddress(address);
            var builder = new Builder(this)
                .SetSession("Kiberkit")
                .SetMtu(mtu);
            builder.AddAddress(ip, prefix);
            builder.AddAddress("fd00::1", 128);
            builder.AddRoute("0.0.0.0", 0);
            builder.AddRoute("::", 0);
            // Keep DNS inside the VPN subnet: public resolvers (1.1.1.1/8.8.8.8)
            // let Android enable Private DNS (DoT) inside the tunnel, which
            // bypasses fake-ip and breaks domain routing. Internal addresses
            // fail DoT validation and fall back to plain DNS hijacked by mihomo.
            builder.AddDnsServer("10.8.2.2");
            builder.AddDnsServer("10.8.2.3");
            // Empty list means no apps through VPN at all; do not establish a tunnel.
            var allowed = VpnAllowlist.LoadEffective();
            if (allowed.Count == 0)
            {
                StopTunnel(generation);
                StopSelf();
                return;
            }

            foreach (var package in allowed)
            {
                try
                {
                    builder.AddAllowedApplication(package);
                }
                catch (Exception)
                {
                }
            }

            var descriptor = builder.Establish() ?? throw new InvalidOperationException("VpnService.Establish returned null");
            _descriptor = descriptor;
            var fd = descriptor.DetachFd();

            if (!IsCurrent(generation, token))
            {
                try { ParcelFileDescriptor.AdoptFd(fd)?.Close(); } catch (Exception) { }
                lock (_sync)
                {
                    if (ReferenceEquals(_descriptor, descriptor))
                    {
                        try { descriptor.Close(); descriptor.Dispose(); } catch (Exception) { }
                        _descriptor = null;
                    }
                }
                return;
            }

            var secret = EnsureSecret();
            var config = MihomoAndroidConfig.Build(profile, fd, key, secret);
            StartMihomo(fd, config);

            if (!IsCurrent(generation, token))
            {
                // A newer start is waiting on the tunnel gate; stop this core
                // silently and let the newer command publish its own state.
                StopCoreOnly();
                return;
            }

            UpdateNotification("Подключение защищено");
            global::Android.Util.Log.Info("KiberkitVpn", "mihomo started, fd=" + fd +
                (autoRecovery ? " (recovered after " + attempt + " attempt(s))" : ""));
            PublishState("connected mihomo " + MihomoVersion(), generation);
            if (autoRecovery) ScheduleVerify(generation);
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Error("KiberkitVpn", "start failed: " + ex);
            if (IsCurrent(generation, token))
            {
                if (autoRecovery)
                {
                    // Keep the foreground service alive and retry: right after
                    // sleep the network may still be coming up.
                    StopCoreOnly();
                    PublishState("reconnecting", generation);
                    UpdateNotification("Переподключение...");
                    ScheduleRetry(generation, attempt + 1);
                }
                else
                {
                    StopTunnel(generation);
                    StopSelf();
                }
            }
            else
            {
                StopCoreOnly();
            }
        }
        finally
        {
            _tunnelGate.Release();
        }
    }

    private void ScheduleRetry(int generation, int attempt)
    {
        var delayMs = System.Math.Min(2000L * System.Math.Max(1, attempt), 15000L);
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay((int)delayMs).ConfigureAwait(false);
            }
            catch (Exception)
            {
            }

            (string Profile, string Key, string Address, int Mtu) p;
            CancellationToken token;
            lock (_sync)
            {
                if (_stopping || generation != _generation || _params is not { } saved) return;
                p = saved;
                token = _cts?.Token ?? CancellationToken.None;
            }
            if (token.IsCancellationRequested) return;
            global::Android.Util.Log.Info("KiberkitVpn", "retry tunnel start, attempt=" + attempt);
            RunTunnel(p.Profile, p.Key, p.Address, p.Mtu, generation, token, autoRecovery: true, attempt);
        });
    }

    private void ScheduleVerify(int generation)
    {
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(1500).ConfigureAwait(false);
            }
            catch (Exception)
            {
            }
            lock (_sync)
            {
                if (_stopping || generation != _generation) return;
            }
            TriggerRecovery("verify");
        });
    }

    private void TriggerRecovery(string reason)
    {
        int generation;
        int seq;
        lock (_sync)
        {
            if (_stopping || _params is null) return;
            generation = _generation;
            seq = ++_recoverySeq;
        }

        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay((int)(reason == "network" ? NetworkDebounceMs : 500)).ConfigureAwait(false);
                lock (_sync)
                {
                    if (_stopping || seq != _recoverySeq || generation != _generation) return;
                }
                await RunRecoveryAsync(reason, generation).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                global::Android.Util.Log.Warn("KiberkitVpn", "recovery error: " + ex.Message);
            }
        });
    }

    private async Task RunRecoveryAsync(string reason, int generation)
    {
        if (!_recoverGate.Wait(0)) return;
        try
        {
            lock (_sync)
            {
                if (_stopping || generation != _generation || _params is null) return;
            }
            if (!CurrentState.StartsWith("connected", StringComparison.OrdinalIgnoreCase)) return;

            if (reason == "verify")
            {
                // After an automatic restart: check first, rebind only if the
                // fresh core did not come up healthy on its own.
                if (await IsTunnelHealthyAsync().ConfigureAwait(false))
                {
                    global::Android.Util.Log.Info("KiberkitVpn", "tunnel check ok (verify)");
                    return;
                }
                TryRebind();
                await Task.Delay(500).ConfigureAwait(false);
            }
            else
            {
                TryRebind();
                await Task.Delay(reason == "network" ? 500 : 250).ConfigureAwait(false);
            }

            if (await IsTunnelHealthyAsync().ConfigureAwait(false))
            {
                global::Android.Util.Log.Info("KiberkitVpn", "tunnel check ok (" + reason + ")");
                return;
            }

            (string Profile, string Key, string Address, int Mtu) p;
            int newGeneration;
            CancellationToken token;
            lock (_sync)
            {
                if (_stopping || generation != _generation || _params is not { } saved) return;
                var now = SystemClock.ElapsedRealtime();
                if (_lastAutoRestartMs != 0 && now - _lastAutoRestartMs < MinAutoRestartIntervalMs) return;
                _lastAutoRestartMs = now;
                p = saved;
                _cts?.Cancel();
                _cts = new CancellationTokenSource();
                token = _cts.Token;
                newGeneration = ++_generation;
                _recoverySeq++;
            }

            global::Android.Util.Log.Warn("KiberkitVpn", "tunnel unhealthy after " + reason + ", restarting");
            PublishState("reconnecting", newGeneration);
            UpdateNotification("Переподключение...");
            await Task.Run(() => RunTunnel(p.Profile, p.Key, p.Address, p.Mtu, newGeneration, token, autoRecovery: true, attempt: 1)).ConfigureAwait(false);
        }
        finally
        {
            _recoverGate.Release();
        }
    }

    private void HandleNetworkAvailable(Network network)
    {
        long handle;
        try { handle = network.NetworkHandle; }
        catch (Exception) { return; }

        var trigger = false;
        lock (_sync)
        {
            // RegisterNetworkCallback reports every physical network, including
            // the initial one(s) at startup. The first event is only a baseline;
            // a new network while another was known (or after a loss) means the
            // tunnel may be pinned to the old interface/NAT mapping.
            var firstSeen = _physicalNetworks.Add(handle);
            var hadOthers = _physicalNetworks.Count > 1;
            var active = _currentState.StartsWith("connected", StringComparison.OrdinalIgnoreCase);
            if (firstSeen && active && (hadOthers || _networkChangedWhileActive))
            {
                _networkChangedWhileActive = false;
                trigger = true;
            }
        }

        if (trigger)
        {
            global::Android.Util.Log.Info("KiberkitVpn", "physical network available, handle=" + handle);
            TriggerRecovery("network");
        }
    }

    private void HandleNetworkLost(Network network)
    {
        long handle;
        try { handle = network.NetworkHandle; }
        catch (Exception) { return; }

        var trigger = false;
        lock (_sync)
        {
            var removed = _physicalNetworks.Remove(handle);
            if (!removed) return;
            var active = _currentState.StartsWith("connected", StringComparison.OrdinalIgnoreCase);
            if (_physicalNetworks.Count == 0)
            {
                // Offline (airplane mode, signal loss): wait for the next network.
                _networkChangedWhileActive = active;
            }
            else if (active)
            {
                // One of several physical networks went away (e.g. Wi-Fi lost,
                // cellular remains) - the default route probably changed.
                _networkChangedWhileActive = false;
                trigger = true;
            }
        }

        if (trigger)
        {
            global::Android.Util.Log.Info("KiberkitVpn", "physical network lost, handle=" + handle);
            TriggerRecovery("network");
        }
    }

    private void HandleScreenOn()
    {
        long now = SystemClock.ElapsedRealtime();
        lock (_sync)
        {
            if (_stopping) return;
            if (_lastWakeCheckMs != 0 && now - _lastWakeCheckMs < WakeCheckThrottleMs) return;
            _lastWakeCheckMs = now;
        }
        TriggerRecovery("wake");
    }

    private static async Task<bool> IsTunnelHealthyAsync()
    {
        try
        {
            var handler = new SocketsHttpHandler
            {
                Proxy = new WebProxy("http://127.0.0.1:7890"),
                UseProxy = true,
                AllowAutoRedirect = false,
                ConnectTimeout = TimeSpan.FromSeconds(5),
            };
            using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(6) };
            using var request = new HttpRequestMessage(HttpMethod.Get, "https://speedtest.net/");
            using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false);
            return (int)response.StatusCode is >= 200 and < 500;
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static void TryRebind()
    {
        try
        {
            var method = LoadMobileClass().GetMethod("rebind");
            if (method is null) return;
            method.Invoke(null);
            global::Android.Util.Log.Info("KiberkitVpn", "wireguard rebind requested");
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Warn("KiberkitVpn", "rebind failed: " + ex.Message);
        }
    }

    private void RegisterMonitoring()
    {
        try
        {
            _connectivity = (ConnectivityManager?)GetSystemService(ConnectivityService);
            if (_connectivity is not null)
            {
                var request = new NetworkRequest.Builder()
                    .AddCapability(NetCapability.Internet)
                    .AddCapability(NetCapability.NotVpn)
                    .Build();
                _networkCallback = new KkNetworkCallback(this);
                _connectivity.RegisterNetworkCallback(request, _networkCallback);
            }
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Warn("KiberkitVpn", "network callback failed: " + ex.Message);
        }

        try
        {
            var filter = new IntentFilter();
            filter.AddAction(Intent.ActionScreenOn);
            filter.AddAction(Intent.ActionUserPresent);
            _screenReceiver = new KkScreenReceiver(this);
            if (Build.VERSION.SdkInt >= BuildVersionCodes.Tiramisu)
                RegisterReceiver(_screenReceiver, filter, ReceiverFlags.NotExported);
            else
                RegisterReceiver(_screenReceiver, filter);
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Warn("KiberkitVpn", "screen receiver failed: " + ex.Message);
        }
    }

    private void UnregisterMonitoring()
    {
        try
        {
            if (_connectivity is not null && _networkCallback is not null)
                _connectivity.UnregisterNetworkCallback(_networkCallback);
        }
        catch (Exception)
        {
        }
        _networkCallback = null;

        try
        {
            if (_screenReceiver is not null) UnregisterReceiver(_screenReceiver);
        }
        catch (Exception)
        {
        }
        _screenReceiver = null;
    }

    private sealed class KkNetworkCallback : ConnectivityManager.NetworkCallback
    {
        private readonly KkVpnService _service;
        public KkNetworkCallback(KkVpnService service) => _service = service;
        public override void OnAvailable(Network network) => _service.HandleNetworkAvailable(network);
        public override void OnLost(Network network) => _service.HandleNetworkLost(network);
    }

    private sealed class KkScreenReceiver : BroadcastReceiver
    {
        private readonly KkVpnService _service;
        public KkScreenReceiver(KkVpnService service) => _service = service;
        public override void OnReceive(Context? context, Intent? intent)
        {
            var action = intent?.Action;
            if (action == Intent.ActionScreenOn || action == Intent.ActionUserPresent)
                _service.HandleScreenOn();
        }
    }

    public override void OnRevoke()
    {
        lock (_sync) { _stopping = true; _recoverySeq++; }
        var generation = BeginStop();
        StopTunnel(generation);
        StopSelf();
        base.OnRevoke();
    }

    public override void OnDestroy()
    {
        lock (_sync) { _stopping = true; _recoverySeq++; }
        var generation = BeginStop();
        StopTunnel(generation);
        UnregisterMonitoring();
        base.OnDestroy();
    }

    private int BeginStop()
    {
        lock (_sync)
        {
            _cts?.Cancel();
            _cts = null;
            return ++_generation;
        }
    }

    private static Java.Lang.Class LoadMobileClass()
    {
        var loader = global::Android.App.Application.Context.ClassLoader;
        return Java.Lang.Class.ForName("mobile.Mobile", true, loader);
    }

    private static void StartMihomo(int fd, string config)
    {
        var home = System.IO.Path.Combine(global::Android.App.Application.Context.FilesDir!.AbsolutePath, "mihomo");
        System.IO.Directory.CreateDirectory(home);

        var cls = LoadMobileClass();
        var longType = Java.Lang.Long.Type;
        var stringType = Java.Lang.Class.ForName("java.lang.String");
        var method = cls.GetMethod("startTun", longType, stringType, stringType);
        method.Invoke(null, Java.Lang.Long.ValueOf(fd), new Java.Lang.String(config), new Java.Lang.String(home));
    }

    private void StopTunnel(int generation)
    {
        StopCoreOnly();
        PublishState("stopped", generation);
        try
        {
            StopForeground(StopForegroundFlags.Remove);
        }
        catch (Exception)
        {
        }
    }

    private void StopCoreOnly()
    {
        try
        {
            var cls = LoadMobileClass();
            cls.GetMethod("stop")?.Invoke(null);
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Warn("KiberkitVpn", "mihomo stop failed: " + ex.Message);
        }

        ParcelFileDescriptor? descriptor;
        lock (_sync)
        {
            descriptor = _descriptor;
            _descriptor = null;
        }
        try
        {
            descriptor?.Close();
            descriptor?.Dispose();
        }
        catch (Exception)
        {
        }
    }

    private void UpdateNotification(string text)
    {
        try
        {
            var manager = (NotificationManager?)GetSystemService(NotificationService);
            manager?.Notify(NotificationId, BuildNotification(text));
        }
        catch (Exception)
        {
        }
    }

    private Notification BuildNotification(string text)
    {
        var intent = new Intent(this, typeof(MainActivity));
        var pending = PendingIntent.GetActivity(this, 0, intent, PendingIntentFlags.Immutable);
        Notification.Builder builder = Build.VERSION.SdkInt >= BuildVersionCodes.O
            ? new Notification.Builder(this, ChannelId)
            : new Notification.Builder(this);

        return builder
            .SetContentTitle("Kiberkit VPN")
            .SetContentText(text)
            .SetSmallIcon(global::Android.Resource.Drawable.IcLockLock)
            .SetContentIntent(pending)
            .SetOngoing(true)
            .Build();
    }

    private static string VpnDir()
    {
        var dir = System.IO.Path.Combine(global::Android.App.Application.Context.FilesDir!.AbsolutePath, "vpn");
        System.IO.Directory.CreateDirectory(dir);
        return dir;
    }

    private static void SaveParams(string profile, string key, string address, int mtu)
    {
        var dir = VpnDir();
        System.IO.File.WriteAllText(System.IO.Path.Combine(dir, "profile.yaml"), profile);
        System.IO.File.WriteAllText(System.IO.Path.Combine(dir, "private.key"), key);
        System.IO.File.WriteAllText(System.IO.Path.Combine(dir, "meta.txt"), address + "\n" + mtu);
    }

    private static (string Profile, string Key, string Address, int Mtu)? LoadParams()
    {
        try
        {
            var dir = VpnDir();
            var profile = System.IO.Path.Combine(dir, "profile.yaml");
            var key = System.IO.Path.Combine(dir, "private.key");
            var meta = System.IO.Path.Combine(dir, "meta.txt");
            if (!System.IO.File.Exists(profile) || !System.IO.File.Exists(key) || !System.IO.File.Exists(meta)) return null;

            var lines = System.IO.File.ReadAllLines(meta);
            if (lines.Length < 2 || !int.TryParse(lines[1], out var mtu)) return null;
            return (System.IO.File.ReadAllText(profile), System.IO.File.ReadAllText(key).Trim(), lines[0].Trim(), mtu);
        }
        catch (Exception)
        {
            return null;
        }
    }

    private static string EnsureSecret()
    {
        var path = System.IO.Path.Combine(VpnDir(), "secret.txt");
        if (System.IO.File.Exists(path))
        {
            var existing = System.IO.File.ReadAllText(path).Trim();
            if (existing.Length > 0) return existing;
        }

        var secret = Guid.NewGuid().ToString("N");
        System.IO.File.WriteAllText(path, secret);
        return secret;
    }

    private void PublishState(string text, int generation)
    {
        lock (_sync)
        {
            if (generation != _generation) return;
            WriteState(text);
        }
    }

    private static void WriteState(string text)
    {
        _currentState = text;
        try
        {
            System.IO.File.WriteAllText(System.IO.Path.Combine(VpnDir(), "state.txt"), text);
        }
        catch (Exception)
        {
        }
    }

    private static volatile string _currentState = "stopped";

    /// <summary>Last service state in this process; UI polls it to avoid a stale label.</summary>
    public static string CurrentState => _currentState;

    private static string MihomoVersion()
    {
        try
        {
            var method = LoadMobileClass().GetMethod("version");
            return method.Invoke(null)?.ToString() ?? "?";
        }
        catch (Exception)
        {
            return "?";
        }
    }

    private static (string Ip, int Prefix) SplitAddress(string address)
    {
        var parts = address.Split('/');
        if (parts.Length == 1) return (parts[0], 32);
        if (!int.TryParse(parts[1], out var prefix) || prefix is < 0 or > 128)
            throw new FormatException("bad address prefix: " + address);
        return (parts[0], prefix);
    }
}
