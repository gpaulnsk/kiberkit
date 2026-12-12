using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.Net;
using Android.OS;
using Java.Lang;
using Exception = System.Exception;

namespace Kiberkit.Android.Maui;

[Service(Name = "org.kiberkit.client.KkVpnService", Permission = "android.permission.BIND_VPN_SERVICE", Exported = false)]
[IntentFilter(new[] { "android.net.VpnService" })]
public class KkVpnService : VpnService
{
    public const string ActionStart = "org.kiberkit.client.START";
    public const string ActionStop = "org.kiberkit.client.STOP";
    public const string ExtraUapi = "uapi";
    public const string ExtraAddress = "address";
    public const string ExtraMtu = "mtu";
    public const int ConsentRequestCode = 1001;

    private const string ChannelId = "kiberkit-vpn";
    private const int NotificationId = 1;

    private Java.Lang.Object? _tunnel;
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
            StopTunnel();
            StopSelf();
            return StartCommandResult.NotSticky;
        }

        var uapi = intent?.GetStringExtra(ExtraUapi);
        var address = intent?.GetStringExtra(ExtraAddress);
        var mtu = intent?.GetIntExtra(ExtraMtu, 1280) ?? 1280;
        if (string.IsNullOrEmpty(uapi) || string.IsNullOrEmpty(address))
        {
            global::Android.Util.Log.Error("KiberkitVpn", "missing uapi/address extras");
            StopSelf();
            return StartCommandResult.NotSticky;
        }

        StartForeground(NotificationId, BuildNotification("Подключение..."));

        try
        {
            var (ip, prefix) = SplitAddress(address);
            var builder = new Builder(this)
                .SetSession("Kiberkit")
                .SetMtu(mtu);
            builder.AddAddress(ip, prefix);
            builder.AddRoute("0.0.0.0", 0);
            builder.AllowFamily(2); // AF_INET only: the server has no IPv6 forwarding.
            builder.AddDnsServer("1.1.1.1");
            builder.AddDnsServer("8.8.8.8");

            _descriptor = builder.Establish() ?? throw new InvalidOperationException("VpnService.Establish returned null");
            var fd = _descriptor.DetachFd();
            _tunnel = NewTunnel(fd, uapi);

            var manager = (NotificationManager?)GetSystemService(NotificationService);
            manager?.Notify(NotificationId, BuildNotification("Подключено"));
            global::Android.Util.Log.Info("KiberkitVpn", "tunnel established, fd=" + fd);
            return StartCommandResult.Sticky;
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Error("KiberkitVpn", "start failed: " + ex);
            StopTunnel();
            StopSelf();
            return StartCommandResult.NotSticky;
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
        StopTunnel();
        base.OnDestroy();
    }

    private static Java.Lang.Object NewTunnel(int fd, string uapi)
    {
        var cls = Java.Lang.Class.ForName("mobile.Mobile");
        var stringType = Java.Lang.Class.ForName("java.lang.String");
        var method = cls.GetMethod("newTunnel", Java.Lang.Long.Type, stringType);
        var result = method.Invoke(null, Java.Lang.Long.ValueOf(fd), new Java.Lang.String(uapi));
        return result ?? throw new InvalidOperationException("newTunnel returned null");
    }

    private void StopTunnel()
    {
        try
        {
            if (_tunnel is not null)
            {
                _tunnel.Class?.GetMethod("close")?.Invoke(_tunnel);
                _tunnel.Dispose();
                _tunnel = null;
            }
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Warn("KiberkitVpn", "tunnel close failed: " + ex.Message);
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

    private static (string Ip, int Prefix) SplitAddress(string address)
    {
        var parts = address.Split('/');
        if (parts.Length == 1) return (parts[0], 32);
        if (!int.TryParse(parts[1], out var prefix) || prefix is < 0 or > 128)
            throw new FormatException("bad address prefix: " + address);
        return (parts[0], prefix);
    }
}
