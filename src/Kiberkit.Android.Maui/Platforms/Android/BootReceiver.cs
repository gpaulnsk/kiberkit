using Android.App;
using Android.Content;
using Android.Net;
using Android.OS;

namespace Kiberkit.Android.Maui;

/// <summary>
/// Starts the tunnel after a device reboot only when the in-app autostart
/// setting is on, VPN consent is already granted and the app list is not empty.
/// System "always-on VPN" is intentionally not required.
/// </summary>
[BroadcastReceiver(Enabled = true, Exported = true)]
[IntentFilter(new[]
{
    Intent.ActionBootCompleted,
    Intent.ActionLockedBootCompleted,
    "android.intent.action.QUICKBOOT_POWERON",
    "com.htc.intent.action.QUICKBOOT_POWERON",
})]
public class BootReceiver : BroadcastReceiver
{
    public override void OnReceive(Context? context, Intent? intent)
    {
        if (context is null) return;
        if (!AppSettings.Autostart) return;
        if (VpnAllowlist.LoadEffective().Count == 0) return;
        if (VpnService.Prepare(context) is not null) return;

        var service = new Intent(context, typeof(KkVpnService));
        try
        {
            if (Build.VERSION.SdkInt >= BuildVersionCodes.O)
                context.StartForegroundService(service);
            else
                context.StartService(service);
        }
        catch (Exception)
        {
            try { context.StartService(service); } catch (Exception) { }
        }
    }
}
