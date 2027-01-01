using System.Text;
using System.Text.RegularExpressions;
using Android.Content;
using Android.Content.PM;
using Android.OS;
using Kiberkit.Android.Maui.ViewModels;
using Kiberkit.Core.WireGuard;
using Microsoft.Maui.ApplicationModel;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Storage;
using ZXing.Net.Maui;

namespace Kiberkit.Android.Maui;

public sealed class AndroidClientPlatform : IClientPlatform
{
    internal static readonly string[] AlwaysListed =
    [
        "com.yandex.browser",
        "com.yandex.browser.lite",
        "com.yandex.browser.beta",
        "com.yandex.browser.alpha",
        "com.android.vending",
        "com.google.android.gms",
        "com.google.android.gsf",
    ];

    public string RootPath => Platform.AppContext.FilesDir!.AbsolutePath;
    public string CacheDirectory => Platform.AppContext.CacheDir!.AbsolutePath;
    public string? ExternalFilesDir => Platform.AppContext.GetExternalFilesDir(null)?.AbsolutePath;
    public string AppVersion => AppInfo.Current.VersionString;
    public string MachineId => $"{Build.Manufacturer}-{Build.Model}-{Build.Id}";
    public string OsVersion => "Android " + Build.VERSION.Release;

    public string DefaultClientName()
    {
        var raw = Build.Model ?? "android";
        var name = Regex.Replace(raw.ToLowerInvariant(), "[^a-z0-9_-]", "");
        return string.IsNullOrEmpty(name) ? "android" : name;
    }

    public bool Autostart
    {
        get => AppSettings.Autostart;
        set => AppSettings.Autostart = value;
    }

    public string? AutoEnroll
    {
        get => MainActivity.AutoEnroll;
        set => MainActivity.AutoEnroll = value;
    }

    public bool AutoStart
    {
        get => MainActivity.AutoStart;
        set => MainActivity.AutoStart = value;
    }

    public string CurrentVpnState => KkVpnService.CurrentState;

    public bool NeedsVpnConsent() =>
        global::Android.Net.VpnService.Prepare(Platform.AppContext) is not null;

    public Task<bool> RequestVpnConsentAsync()
    {
        var context = Platform.AppContext;
        var prepare = global::Android.Net.VpnService.Prepare(context);
        if (prepare is null) return Task.FromResult(true);

        var activity = Platform.CurrentActivity;
        if (activity is null) return Task.FromResult(false);

        var completion = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        MainActivity.VpnConsent = consent =>
            MainThread.BeginInvokeOnMainThread(() => { completion.TrySetResult(consent); });
        activity.StartActivityForResult(prepare, KkVpnService.ConsentRequestCode);
        return completion.Task;
    }

    public void StartVpnService(string profile, string key, WireGuardPeerConfig peer)
    {
        var context = Platform.AppContext;
        var intent = new Intent(context, typeof(KkVpnService));
        intent.SetAction(KkVpnService.ActionStart);
        intent.PutExtra(KkVpnService.ExtraProfile, profile);
        intent.PutExtra(KkVpnService.ExtraKey, key);
        intent.PutExtra(KkVpnService.ExtraAddress, peer.AddressCidr);
        intent.PutExtra(KkVpnService.ExtraMtu, peer.Mtu);

        if (Build.VERSION.SdkInt >= BuildVersionCodes.O) context.StartForegroundService(intent);
        else context.StartService(intent);
    }

    public void StopVpnService()
    {
        var context = Platform.AppContext;
        var intent = new Intent(context, typeof(KkVpnService));
        intent.SetAction(KkVpnService.ActionStop);
        context.StartService(intent);
        context.StopService(new Intent(context, typeof(KkVpnService)));
    }

    public async Task<string?> PickTransferJsonAsync()
    {
        try
        {
            var file = await FilePicker.Default.PickAsync(new PickOptions { PickerTitle = "Пакет переноса Киберкит" });
            if (file is null) return null;
            await using var stream = await file.OpenReadAsync();
            using var reader = new StreamReader(stream, Encoding.UTF8);
            return await reader.ReadToEndAsync();
        }
        catch (Exception)
        {
            return null;
        }
    }

    public async Task<string?> ScanQrAsync()
    {
        var status = await MainThread.InvokeOnMainThreadAsync(() => Permissions.RequestAsync<Permissions.Camera>());
        if (status != PermissionStatus.Granted) return null;
        if (!BarcodeScanning.IsSupported) return null;
        var root = Application.Current?.Windows.FirstOrDefault()?.Page;
        if (root is null) return null;
        var page = new QrScanPage();
        await MainThread.InvokeOnMainThreadAsync(async () =>
        {
            try { await root.Navigation.PushModalAsync(page, false); }
            catch (Exception) when (Shell.Current is not null)
            {
                await Shell.Current.Navigation.PushModalAsync(page, false);
            }
        });
        try
        {
            return await page.Result;
        }
        finally
        {
            await MainThread.InvokeOnMainThreadAsync(async () =>
            {
                try
                {
                    if (root.Navigation.ModalStack.Contains(page))
                        await root.Navigation.PopModalAsync(false);
                }
                catch (Exception)
                {
                }
            });
        }
    }

    public void OpenVpnSettings()
    {
        var intent = new Intent(global::Android.Provider.Settings.ActionVpnSettings);
        intent.AddFlags(ActivityFlags.NewTask);
        Platform.AppContext.StartActivity(intent);
    }

    public void OpenAutostartSettings()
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

    public HashSet<string> LoadAllowlist() => VpnAllowlist.Load();

    public void SetAllowlist(string package, bool included) => VpnAllowlist.Set(package, included);

    public int EffectiveAllowlistCount() => VpnAllowlist.LoadEffective().Count;

    public IReadOnlyList<InstalledAppInfo> GetInstalledApps()
    {
        var manager = Platform.AppContext.PackageManager!;
        var self = Platform.AppContext.PackageName;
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

        var result = new List<InstalledAppInfo>();
        foreach (var app in installed)
        {
            var packageName = app.PackageName;
            if (packageName is null || packageName == self) continue;
            if (!AlwaysListed.Contains(packageName) && manager.GetLaunchIntentForPackage(packageName) is null) continue;
            var label = manager.GetApplicationLabel(app)?.ToString() ?? packageName;
            result.Add(new InstalledAppInfo(packageName, label));
        }

        return result;
    }

    public bool CanRequestPackageInstalls()
    {
        var context = Platform.AppContext;
        if (Build.VERSION.SdkInt < BuildVersionCodes.O) return true;
        return context.PackageManager!.CanRequestPackageInstalls();
    }

    public void OpenInstallPermissionSettings()
    {
        var context = Platform.AppContext;
        var settings = new Intent(global::Android.Provider.Settings.ActionManageUnknownAppSources);
        settings.SetData(global::Android.Net.Uri.Parse("package:" + context.PackageName));
        settings.AddFlags(ActivityFlags.NewTask);
        context.StartActivity(settings);
    }

    public void OpenInstaller(string apkPath)
    {
        var context = Platform.AppContext;
        var uri = AndroidX.Core.Content.FileProvider.GetUriForFile(
            context,
            context.PackageName + ".fileprovider",
            new Java.IO.File(apkPath));
        var intent = new Intent(Intent.ActionView);
        intent.SetDataAndType(uri, "application/vnd.android.package-archive");
        intent.AddFlags(ActivityFlags.GrantReadUriPermission | ActivityFlags.NewTask);
        context.StartActivity(intent);
    }

    public void LogInfo(string tag, string message) => global::Android.Util.Log.Info(tag, message);
}
