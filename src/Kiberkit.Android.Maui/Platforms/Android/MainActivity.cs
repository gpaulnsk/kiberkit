using System.Text;
using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.OS;

namespace Kiberkit.Android.Maui;

[Activity(Theme = "@style/Kiberkit.SplashTheme", MainLauncher = true, LaunchMode = LaunchMode.SingleTop,
    ConfigurationChanges = ConfigChanges.ScreenSize | ConfigChanges.Orientation | ConfigChanges.UiMode |
                           ConfigChanges.ScreenLayout | ConfigChanges.SmallestScreenSize | ConfigChanges.Density)]
[IntentFilter(new[] { Intent.ActionView }, Categories = new[] { Intent.CategoryDefault, Intent.CategoryBrowsable },
    DataScheme = "kiberkit", DataHost = "enroll")]
public class MainActivity : MauiAppCompatActivity
{
    public static bool AutoStart;
    public static string? AutoEnroll;
    public static Action<bool>? VpnConsent;
    public static Action? PendingJoinReady;

    protected override void OnCreate(Bundle? savedInstanceState)
    {
        base.OnCreate(savedInstanceState);
        if (Window is not null)
        {
            Window.SetStatusBarColor(global::Android.Graphics.Color.ParseColor("#201D1D"));
            Window.SetNavigationBarColor(global::Android.Graphics.Color.ParseColor("#201D1D"));
        }
        AutoStart = Intent?.GetBooleanExtra("autostart", false) ?? false;
        AutoEnroll = Intent?.GetStringExtra("enroll");
        if (!string.IsNullOrWhiteSpace(AutoEnroll)) AutoStart = true;
        HandleJoinIntent(Intent);
    }

    protected override void OnNewIntent(Intent? intent)
    {
        base.OnNewIntent(intent);
        Intent = intent;
        HandleJoinIntent(intent);
    }

    private static void HandleJoinIntent(Intent? intent)
    {
        var data = intent?.DataString;
        if (string.IsNullOrWhiteSpace(data) || !data.StartsWith("kiberkit://enroll", StringComparison.OrdinalIgnoreCase))
            return;
        try
        {
            var context = global::Android.App.Application.Context;
            var dir = Path.Combine(context.FilesDir!.AbsolutePath, "data");
            Directory.CreateDirectory(dir);
            File.WriteAllText(Path.Combine(dir, "pending-join.txt"), data, new UTF8Encoding(false));
            PendingJoinReady?.Invoke();
        }
        catch (Exception)
        {
        }
    }

    protected override void OnActivityResult(int requestCode, Result resultCode, Intent? data)
    {
        base.OnActivityResult(requestCode, resultCode, data);
        if (requestCode == KkVpnService.ConsentRequestCode)
            VpnConsent?.Invoke(resultCode == Result.Ok);
    }
}
