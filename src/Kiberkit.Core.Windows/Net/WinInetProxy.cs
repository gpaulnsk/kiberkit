using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace Kiberkit.Core.Windows.Net;

public static class NetworkPorts
{
    public static bool IsFree(int port)
    {
        try
        {
            var listener = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, port);
            listener.Start();
            listener.Stop();
            return true;
        }
        catch (System.Net.Sockets.SocketException)
        {
            return false;
        }
    }

    public static bool IsListening(int port) => !IsFree(port);
}

/// <summary>
/// Sets and restores the WinINet system proxy. The previous state is saved to
/// data/proxy-backup.json before the first change, like Set-MiniSystemProxy.
/// </summary>
public sealed class WinInetProxy
{
    private const string SettingsKey = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
    private const int InternetOptionRefresh = 37;
    private const int InternetOptionSettingsChanged = 39;

    private readonly string _backupPath;

    public WinInetProxy(string backupPath)
    {
        if (string.IsNullOrWhiteSpace(backupPath)) throw new ArgumentException("backup path is required", nameof(backupPath));
        _backupPath = backupPath;
    }

    public void Set(int port)
    {
        using var key = OpenKey();
        if (!File.Exists(_backupPath))
        {
            var backup = new ProxyBackup
            {
                ProxyEnable = key.GetValue("ProxyEnable") is int value ? value : 0,
                ProxyServer = key.GetValue("ProxyServer") as string ?? string.Empty,
                ProxyOverride = key.GetValue("ProxyOverride") as string ?? string.Empty,
                AutoConfigUrl = key.GetValue("AutoConfigURL") as string ?? string.Empty,
            };
            var directory = Path.GetDirectoryName(_backupPath);
            if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
            File.WriteAllText(_backupPath, System.Text.Json.JsonSerializer.Serialize(backup));
        }

        if (string.IsNullOrEmpty(key.GetValue("ProxyOverride") as string)) key.SetValue("ProxyOverride", "<local>");
        key.SetValue("ProxyServer", $"127.0.0.1:{port}");
        key.SetValue("ProxyEnable", 1, RegistryValueKind.DWord);
        if (!string.IsNullOrEmpty(key.GetValue("AutoConfigURL") as string)) key.DeleteValue("AutoConfigURL", throwOnMissingValue: false);

        Refresh();
    }

    public bool Reset(int port)
    {
        using var key = OpenKey();
        var ours = $"127.0.0.1:{port}";
        var server = key.GetValue("ProxyServer") as string ?? string.Empty;
        if (!string.IsNullOrEmpty(server) && !string.Equals(server, ours, StringComparison.OrdinalIgnoreCase)) return false;
        if (!File.Exists(_backupPath)) return false;

        var changed = false;
        try
        {
            var backup = System.Text.Json.JsonSerializer.Deserialize<ProxyBackup>(File.ReadAllText(_backupPath)) ?? new ProxyBackup();
            if (backup.ProxyEnable == 1 && !string.IsNullOrEmpty(backup.ProxyServer))
            {
                key.SetValue("ProxyServer", backup.ProxyServer);
                key.SetValue("ProxyEnable", 1, RegistryValueKind.DWord);
            }
            else
            {
                key.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
                key.DeleteValue("ProxyServer", throwOnMissingValue: false);
            }

            if (!string.IsNullOrEmpty(backup.AutoConfigUrl)) key.SetValue("AutoConfigURL", backup.AutoConfigUrl);
            else key.DeleteValue("AutoConfigURL", throwOnMissingValue: false);

            changed = true;
        }
        catch (System.Text.Json.JsonException)
        {
        }
        finally
        {
            File.Delete(_backupPath);
        }

        if (changed) Refresh();
        return changed;
    }

    /// <summary>Clears a dead client proxy when nothing listens on the port.</summary>
    public bool RestoreIfDead(int port)
    {
        if (NetworkPorts.IsListening(port)) return false;

        using var key = OpenKey();
        var ours = $"127.0.0.1:{port}";
        if (!string.Equals(key.GetValue("ProxyServer") as string, ours, StringComparison.OrdinalIgnoreCase)) return false;
        if (Reset(port)) return true;

        key.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
        key.DeleteValue("ProxyServer", throwOnMissingValue: false);
        Refresh();
        return true;
    }

    public bool IsSet(int port)
    {
        using var key = Registry.CurrentUser.OpenSubKey(SettingsKey);
        return key?.GetValue("ProxyEnable") is int enabled && enabled == 1 &&
               string.Equals(key.GetValue("ProxyServer") as string, $"127.0.0.1:{port}", StringComparison.OrdinalIgnoreCase);
    }

    private static RegistryKey OpenKey() =>
        Registry.CurrentUser.CreateSubKey(SettingsKey, writable: true)
        ?? throw new InvalidOperationException("cannot open Internet Settings key");

    private static void Refresh()
    {
        InternetSetOption(IntPtr.Zero, InternetOptionSettingsChanged, IntPtr.Zero, 0);
        InternetSetOption(IntPtr.Zero, InternetOptionRefresh, IntPtr.Zero, 0);
    }

    [DllImport("wininet.dll", SetLastError = true)]
    private static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);

    private sealed class ProxyBackup
    {
        public int ProxyEnable { get; set; }
        public string ProxyServer { get; set; } = string.Empty;
        public string ProxyOverride { get; set; } = string.Empty;
        public string AutoConfigUrl { get; set; } = string.Empty;
    }
}
