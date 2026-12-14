using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.Net;
using Android.OS;
using Java.Lang;
using Kiberkit.Core.Mini;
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

    private volatile bool _stopRequested;
    private ParcelFileDescriptor? _descriptor;

    public override void OnCreate()
    {
        base.OnCreate();
        if (Build.VERSION.SdkInt >= BuildVersionCodes.O)
        {
            var manager = (NotificationManager?)GetSystemService(NotificationService);
            manager?.CreateNotificationChannel(new NotificationChannel(ChannelId, "Kiberkit VPN", NotificationImportance.Low));
        }
    }

    public override StartCommandResult OnStartCommand(Intent? intent, StartCommandFlags flags, int startId)
    {
        if (intent?.Action == ActionStop)
        {
            _stopRequested = true;
            StopTunnel();
            StopSelf();
            return StartCommandResult.NotSticky;
        }

        _stopRequested = false;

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
                StopSelf();
                return StartCommandResult.NotSticky;
            }

            profile = stored.Profile;
            key = stored.Key;
            address = stored.Address;
            mtu = stored.Mtu;
        }

        StartForeground(NotificationId, BuildNotification("Подключение..."));
        WriteState("starting");
        _ = Task.Run(() => StartTunnel(profile, key, address, mtu));
        return StartCommandResult.Sticky;
    }

    private void StartTunnel(string profile, string key, string address, int mtu)
    {
        try
        {
            if (_stopRequested)
            {
                WriteState("stopped");
                return;
            }

            SaveParams(profile, key, address, mtu);

            var (ip, prefix) = SplitAddress(address);
            var builder = new Builder(this)
                .SetSession("Kiberkit")
                .SetMtu(mtu);
            builder.AddAddress(ip, prefix);
            builder.AddAddress("fd00::1", 128);
            builder.AddRoute("0.0.0.0", 0);
            builder.AddRoute("::", 0);
            builder.AddDnsServer("1.1.1.1");
            builder.AddDnsServer("8.8.8.8");
            // Only the allowlisted apps use the tunnel; everything else goes direct.
            var allowed = VpnAllowlist.Load();
            if (allowed.Count > 0)
            {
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
            }
            else
            {
                // Fallback: all apps, but never route our own sockets through the tunnel.
                builder.AddDisallowedApplication(PackageName!);
            }

            _descriptor = builder.Establish() ?? throw new InvalidOperationException("VpnService.Establish returned null");
            var fd = _descriptor.DetachFd();

            if (_stopRequested)
            {
                try { ParcelFileDescriptor.AdoptFd(fd)?.Close(); } catch (Exception) { }
                WriteState("stopped");
                return;
            }

            var secret = EnsureSecret();
            var config = MihomoAndroidConfig.Build(profile, fd, key, secret);
            StartMihomo(fd, config);

            if (_stopRequested)
            {
                StopTunnel();
                return;
            }

            var manager = (NotificationManager?)GetSystemService(NotificationService);
            manager?.Notify(NotificationId, BuildNotification("Подключено"));
            global::Android.Util.Log.Info("KiberkitVpn", "mihomo started, fd=" + fd);
            WriteState("connected mihomo " + MihomoVersion());
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Error("KiberkitVpn", "start failed: " + ex);
            StopTunnel();
            StopSelf();
        }
    }

    public override void OnRevoke()
    {
        StopTunnel();
        StopSelf();
        base.OnRevoke();
    }

    public override void OnDestroy()
    {
        _stopRequested = true;
        StopTunnel();
        base.OnDestroy();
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

    private void StopTunnel()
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

        try
        {
            _descriptor?.Close();
            _descriptor?.Dispose();
            _descriptor = null;
        }
        catch (Exception)
        {
        }

        StopForeground(StopForegroundFlags.Remove);
        WriteState("stopped");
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

    private static void WriteState(string text)
    {
        CurrentState = text;
        try
        {
            System.IO.File.WriteAllText(System.IO.Path.Combine(VpnDir(), "state.txt"), text);
        }
        catch (Exception)
        {
        }
    }

    /// <summary>Last service state in this process; UI polls it to avoid a stale label.</summary>
    public static string CurrentState { get; private set; } = "stopped";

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
