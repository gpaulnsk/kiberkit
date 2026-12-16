using System.Diagnostics;
using System.IO;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Windows.Core;
using Kiberkit.Core.Windows.Net;
using Kiberkit.Core.Windows.Startup;

namespace Kiberkit.Windows.Wpf.ViewModels;

/// <summary>Platform wrapper around the mihomo process lifecycle.</summary>
public interface IClientCoreService : IDisposable
{
    Task<MihomoRunResult> StartAsync(string exePath, string runtimePath, int proxyPort, int dnsPort, int apiPort, string secret, CancellationToken ct = default);

    bool Stop(string coreDir);

    MihomoStatus GetStatus(int proxyPort);
}

public sealed class ClientCoreService : IClientCoreService
{
    private readonly MihomoProcess _process;

    public ClientCoreService(string root)
    {
        _process = new MihomoProcess(root);
    }

    public Task<MihomoRunResult> StartAsync(string exePath, string runtimePath, int proxyPort, int dnsPort, int apiPort, string secret, CancellationToken ct = default) =>
        _process.StartAsync(exePath, runtimePath, proxyPort, dnsPort, apiPort, secret, ct);

    public bool Stop(string coreDir) => _process.Stop(coreDir);

    public MihomoStatus GetStatus(int proxyPort) => _process.GetStatus(proxyPort);

    public void Dispose() => _process.Dispose();
}

/// <summary>Platform wrapper around the WinINet system proxy.</summary>
public interface ISystemProxyService
{
    void Set(int port);

    bool Reset(int port);

    bool RestoreIfDead(int port);

    bool IsSet(int port);
}

public sealed class SystemProxyService : ISystemProxyService
{
    private readonly WinInetProxy _proxy;

    public SystemProxyService(string backupPath)
    {
        _proxy = new WinInetProxy(backupPath);
    }

    public void Set(int port) => _proxy.Set(port);

    public bool Reset(int port) => _proxy.Reset(port);

    public bool RestoreIfDead(int port) => _proxy.RestoreIfDead(port);

    public bool IsSet(int port) => _proxy.IsSet(port);
}

/// <summary>Platform wrapper around the Windows Run key autostart entry.</summary>
public interface IAutostartService
{
    bool IsEnabled();

    void Set();

    void Remove();
}

public sealed class WindowsAutostartService : IAutostartService
{
    private const string DefaultName = "Kiberkit";
    private const string LegacyName = "KiberkitMini";
    private readonly string _name;

    public WindowsAutostartService(string name = DefaultName)
    {
        _name = name;
    }

    public bool IsEnabled()
    {
        try
        {
            if (Autostart.IsEnabled(_name)) return true;
            if (string.Equals(_name, DefaultName, StringComparison.OrdinalIgnoreCase) && Autostart.IsEnabled(LegacyName))
            {
                Autostart.Set(_name, Command());
                Autostart.Remove(LegacyName);
                return true;
            }
            return false;
        }
        catch (Exception)
        {
            return false;
        }
    }

    public void Set()
    {
        Autostart.Set(_name, Command());
        if (string.Equals(_name, DefaultName, StringComparison.OrdinalIgnoreCase)) Autostart.Remove(LegacyName);
    }

    public void Remove()
    {
        Autostart.Remove(_name);
        if (string.Equals(_name, DefaultName, StringComparison.OrdinalIgnoreCase)) Autostart.Remove(LegacyName);
    }

    private static string Command()
    {
        var exe = Process.GetCurrentProcess().MainModule?.FileName ?? string.Empty;
        return "\"" + exe + "\"";
    }
}

/// <summary>Starts the downloaded update helper and passes it the package/target arguments.</summary>
public interface IUpdateLaunchService
{
    void Launch(string zipPath);
}

public sealed class WindowsUpdateLaunchService : IUpdateLaunchService
{
    public void Launch(string zipPath)
    {
        var exe = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "Kiberkit.Windows.Wpf.exe");
        var helperDir = Path.Combine(Path.GetTempPath(), "kk-update", "helper");
        if (Directory.Exists(helperDir)) Directory.Delete(helperDir, recursive: true);
        Directory.CreateDirectory(helperDir);
        foreach (var file in Directory.GetFiles(AppContext.BaseDirectory))
            File.Copy(file, Path.Combine(helperDir, Path.GetFileName(file)), overwrite: true);

        var startInfo = new ProcessStartInfo(Path.Combine(helperDir, Path.GetFileName(exe))) { UseShellExecute = false };
        startInfo.ArgumentList.Add("--apply-update");
        startInfo.ArgumentList.Add(zipPath);
        startInfo.ArgumentList.Add("--target");
        startInfo.ArgumentList.Add(AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar));
        startInfo.ArgumentList.Add("--wait-pid");
        startInfo.ArgumentList.Add(Environment.ProcessId.ToString());
        startInfo.ArgumentList.Add("--restart");
        Process.Start(startInfo);
    }
}

public sealed class ClientPlatform
{
    public required string Root { get; init; }

    public required IClientCoreService Core { get; init; }

    public required ISystemProxyService Proxy { get; init; }

    public required IAutostartService Autostart { get; init; }

    public required IUpdateLaunchService UpdateLauncher { get; init; }

    public static ClientPlatform Create(string? root = null)
    {
        var resolved = !string.IsNullOrWhiteSpace(root) ? root! : ClientPaths.RootFromEnvironment();
        return new ClientPlatform
        {
            Root = resolved,
            Core = new ClientCoreService(resolved),
            Proxy = new SystemProxyService(Path.Combine(resolved, "data", "proxy-backup.json")),
            Autostart = new WindowsAutostartService(),
            UpdateLauncher = new WindowsUpdateLaunchService(),
        };
    }
}
