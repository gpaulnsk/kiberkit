using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.OS;

namespace Kiberkit.Android.Maui;

[Activity(Theme = "@style/Maui.SplashTheme", MainLauncher = true, LaunchMode = LaunchMode.SingleTop,
    ConfigurationChanges = ConfigChanges.ScreenSize | ConfigChanges.Orientation | ConfigChanges.UiMode |
                           ConfigChanges.ScreenLayout | ConfigChanges.SmallestScreenSize | ConfigChanges.Density)]
public class MainActivity : MauiAppCompatActivity
{
    public static bool AutoStart;
    public static string? AutoEnroll;
    public static Action<bool>? VpnConsent;

    protected override void OnCreate(Bundle? savedInstanceState)
    {
        base.OnCreate(savedInstanceState);
        if (Window is not null)
        {
            Window.SetStatusBarColor(Android.Graphics.Color.ParseColor("#201D1D"));
            Window.SetNavigationBarColor(Android.Graphics.Color.ParseColor("#201D1D"));
            if (Build.VERSION.SdkInt >= BuildVersionCodes.Q)
                Window.SetNavigationBarContrastEnforced(false);
        }
        AutoStart = Intent?.GetBooleanExtra("autostart", false) ?? false;
        AutoEnroll = Intent?.GetStringExtra("enroll");
        if (!string.IsNullOrWhiteSpace(AutoEnroll)) AutoStart = true;
    }

    protected override void OnActivityResult(int requestCode, Result resultCode, Intent? data)
    {
        base.OnActivityResult(requestCode, resultCode, data);
        if (requestCode == KkVpnService.ConsentRequestCode)
            VpnConsent?.Invoke(resultCode == Result.Ok);
    }
}
