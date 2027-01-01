using Kiberkit.Core.WireGuard;

namespace Kiberkit.Android.Maui.ViewModels;

public sealed record InstalledAppInfo(string Package, string Label);

public interface IClientPlatform
{
    string RootPath { get; }
    string CacheDirectory { get; }
    string? ExternalFilesDir { get; }
    string AppVersion { get; }
    string MachineId { get; }
    string OsVersion { get; }
    string DefaultClientName();

    bool Autostart { get; set; }
    string? AutoEnroll { get; set; }
    bool AutoStart { get; set; }

    string CurrentVpnState { get; }
    bool NeedsVpnConsent();
    Task<bool> RequestVpnConsentAsync();
    void StartVpnService(string profile, string key, WireGuardPeerConfig peer);
    void StopVpnService();

    void OpenVpnSettings();
    void OpenAutostartSettings();
    Task<string?> PickTransferJsonAsync();
    Task<string?> ScanQrAsync();

    HashSet<string> LoadAllowlist();
    void SetAllowlist(string package, bool included);
    int EffectiveAllowlistCount();
    IReadOnlyList<InstalledAppInfo> GetInstalledApps();

    bool CanRequestPackageInstalls();
    void OpenInstallPermissionSettings();
    void OpenInstaller(string apkPath);

    void LogInfo(string tag, string message);
}
