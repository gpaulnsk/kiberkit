using Android.Content;
using Android.Net;
using Android.OS;
using Kiberkit.Core.WireGuard;

namespace Kiberkit.Android.Maui;

public partial class MainPage : ContentPage
{
    private (string Profile, string Key, WireGuardPeerConfig Peer)? _pending;

    public MainPage()
    {
        InitializeComponent();
        Loaded += OnLoaded;
    }

    private void OnLoaded(object? sender, EventArgs e)
    {
        if (!MainActivity.AutoStart) return;
        MainActivity.AutoStart = false;
        _ = ConnectAsync();
    }

    private async void Connect_Clicked(object? sender, EventArgs e) => await ConnectAsync();

    private void Disconnect_Clicked(object? sender, EventArgs e)
    {
        var context = Platform.AppContext;
        var intent = new Intent(context, typeof(KkVpnService));
        intent.SetAction(KkVpnService.ActionStop);
        context.StartService(intent);
        StatusLabel.Text = "отключено";
    }

    private async Task ConnectAsync()
    {
        try
        {
            var context = Platform.AppContext;
            var dir = context.GetExternalFilesDir(null)?.AbsolutePath ?? context.FilesDir!.AbsolutePath;
            var profilePath = Path.Combine(dir, "vpn-profile.yaml");
            var keyPath = Path.Combine(dir, "wg-private.key");
            if (!File.Exists(profilePath) || !File.Exists(keyPath))
            {
                DetailLabel.Text = "нет vpn-profile.yaml / wg-private.key в " + dir;
                return;
            }

            var profile = await File.ReadAllTextAsync(profilePath);
            var key = (await File.ReadAllTextAsync(keyPath)).Trim();
            var peer = WireGuardUapi.ParseProfile(profile);

            var prepare = VpnService.Prepare(context);
            if (prepare is not null)
            {
                _pending = (profile, key, peer);
                MainActivity.VpnConsent = consent => MainThread.BeginInvokeOnMainThread(() =>
                {
                    if (consent && _pending is { } pending) StartService(pending.Profile, pending.Key, pending.Peer);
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
            DetailLabel.Text = "error: " + ex.Message;
        }
    }

    private void StartService(string profile, string key, WireGuardPeerConfig peer)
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

        StatusLabel.Text = "VPN запускается";
        DetailLabel.Text = $"{peer.Server}:{peer.Port}  {peer.AddressCidr}";
        _ = ProbeAsync();
    }

    private async Task ProbeAsync()
    {
        await Task.Delay(6000);
        try
        {
            global::Android.Util.Log.Info("KiberkitVpn", "app probe start");
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
            using var response = await http.GetAsync("https://www.gstatic.com/generate_204");
            var code = (int)response.StatusCode;
            global::Android.Util.Log.Info("KiberkitVpn", "app probe http " + code);
            MainThread.BeginInvokeOnMainThread(() =>
            {
                StatusLabel.Text = "VPN подключён";
                DetailLabel.Text = "app probe (direct): HTTP " + code;
            });
        }
        catch (Exception ex)
        {
            global::Android.Util.Log.Error("KiberkitVpn", "app probe error: " + ex.Message);
            MainThread.BeginInvokeOnMainThread(() => DetailLabel.Text = "app probe error: " + ex.Message);
        }
    }
}
