using Android.App;
using Android.Content.PM;
using Android.OS;

namespace Kiberkit.Admin.Android;

[Activity(Theme = "@style/KiberkitAdmin.SplashTheme", MainLauncher = true, LaunchMode = LaunchMode.SingleTop,
    ConfigurationChanges = ConfigChanges.ScreenSize | ConfigChanges.Orientation | ConfigChanges.UiMode |
                           ConfigChanges.ScreenLayout | ConfigChanges.SmallestScreenSize | ConfigChanges.Density)]
public class MainActivity : MauiAppCompatActivity
{
    protected override void OnCreate(Bundle? savedInstanceState)
    {
        base.OnCreate(savedInstanceState);
        if (Window is not null)
        {
            Window.SetStatusBarColor(global::Android.Graphics.Color.ParseColor("#201D1D"));
            Window.SetNavigationBarColor(global::Android.Graphics.Color.ParseColor("#201D1D"));
        }
    }
}
