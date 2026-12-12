using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using Kiberkit.Core.Mini;
using Kiberkit.Core.Settings;
using Kiberkit.Core.Windows.Core;
using Kiberkit.Core.Windows.Net;

namespace Kiberkit.Windows.Wpf;

/// <summary>Headless check of the Mini core lifecycle on a build machine.</summary>
internal static class SelfTest
{
    public static async Task<int> RunAsync(string outputPath)
    {
        var lines = new List<string>();
        var root = Environment.GetEnvironmentVariable("KK_MINI_ROOT") is { Length: > 0 } custom
            ? custom
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit", "Mini");
        lines.Add("root=" + root);

        MiniSettings? settings = null;
        MihomoProcess? core = null;
        WinInetProxy? proxy = null;
        var coreDir = Path.Combine(root, "core");

        try
        {
            settings = new SettingsStore(Path.Combine(root, "settings.json")).Load();
            var profile = FindProfile(root, settings.Profile);
            lines.Add("profile=" + (profile ?? "missing"));
            if (profile is null)
            {
                lines.Add("result=FAIL profile missing");
                Write(outputPath, lines);
                return 1;
            }

            var exe = FindCore(root);
            lines.Add("exe=" + (exe ?? "missing"));
            if (exe is null)
            {
                lines.Add("result=SKIP mihomo missing");
                Write(outputPath, lines);
                return 2;
            }

            var text = File.ReadAllText(profile);
            var keyPath = Path.Combine(root, "data", "wg-private.key");
            var key = File.Exists(keyPath) ? File.ReadAllText(keyPath).Trim() : null;
            var secret = new SecretStore(Path.Combine(root, "data", "secret.txt")).GetOrCreate();
            var built = RuntimeConfig.Build(text, settings.ProxyPort, settings.DnsPort, settings.ApiPort, secret, key);

            var dataDir = Path.Combine(root, "data");
            Directory.CreateDirectory(dataDir);
            var runtime = Path.Combine(dataDir, "runtime.yaml");
            File.WriteAllText(runtime, built.Yaml, new UTF8Encoding(false));

            core = new MihomoProcess(root);
            var run = await core.StartAsync(exe, runtime, settings.ProxyPort, settings.DnsPort, settings.ApiPort, secret);
            lines.Add($"started=1 version={run.Version} pid={run.Pid}");

            proxy = new WinInetProxy(Path.Combine(dataDir, "proxy-backup.json"));
            proxy.Set(settings.ProxyPort);
            lines.Add("proxy_set=" + (proxy.IsSet(settings.ProxyPort) ? "1" : "0"));

            var uri = new Uri("https://www.gstatic.com/generate_204");
            var proxied = await ProbeAsync(uri, settings.ProxyPort, viaProxy: true);
            lines.Add($"proxy_probe={proxied.Code} time={proxied.Time:0.000}" + (proxied.Error is null ? string.Empty : " error=" + proxied.Error));

            var direct = await ProbeAsync(uri, settings.ProxyPort, viaProxy: false);
            lines.Add($"direct_probe={direct.Code} time={direct.Time:0.000}");

            var deepl = await ProbeAsync(new Uri("https://www.deepl.com/"), settings.ProxyPort, viaProxy: true);
            lines.Add($"proxy_deepl={deepl.Code} time={deepl.Time:0.000}" + (deepl.Error is null ? string.Empty : " error=" + deepl.Error));

            var exit = await ProbeTextAsync(new Uri("https://api.ipify.org"), settings.ProxyPort);
            lines.Add($"exit_ip={(exit.Body ?? "n/a")}" + (exit.Error is null ? string.Empty : " error=" + exit.Error));

            lines.Add("proxy_reset=" + (proxy.Reset(settings.ProxyPort) ? "1" : "0"));
            proxy = null;
            lines.Add("stopped=" + (core.Stop(coreDir) ? "1" : "0"));
            core.Dispose();
            core = null;

            var pass = deepl.Code == 200;
            lines.Add("result=" + (pass ? "PASS" : "FAIL"));
            Write(outputPath, lines);
            return pass ? 0 : 1;
        }
        catch (Exception ex)
        {
            lines.Add("result=FAIL " + ex.GetType().Name + ": " + ex.Message);
            Write(outputPath, lines);
            return 1;
        }
        finally
        {
            if (settings is not null && proxy is not null)
            {
                try { proxy.Reset(settings.ProxyPort); } catch (Exception) { }
            }
            try { core?.Stop(coreDir); } catch (Exception) { }
            core?.Dispose();
        }
    }

    private static async Task<(int Code, double Time, string? Error)> ProbeAsync(Uri uri, int port, bool viaProxy)
    {
        using var handler = viaProxy
            ? new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{port}"), UseProxy = true }
            : new HttpClientHandler { UseProxy = false };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(20) };

        var stopwatch = Stopwatch.StartNew();
        try
        {
            using var response = await client.GetAsync(uri);
            stopwatch.Stop();
            return ((int)response.StatusCode, stopwatch.Elapsed.TotalSeconds, null);
        }
        catch (Exception ex)
        {
            stopwatch.Stop();
            return (0, stopwatch.Elapsed.TotalSeconds, ex.GetType().Name + ": " + ex.Message);
        }
    }

    private static async Task<(int Code, string? Body, string? Error)> ProbeTextAsync(Uri uri, int port)
    {
        using var handler = new HttpClientHandler { Proxy = new WebProxy($"http://127.0.0.1:{port}"), UseProxy = true };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(20) };
        try
        {
            using var response = await client.GetAsync(uri);
            var body = await response.Content.ReadAsStringAsync();
            return ((int)response.StatusCode, body.Trim(), null);
        }
        catch (Exception ex)
        {
            return (0, null, ex.GetType().Name + ": " + ex.Message);
        }
    }

    private static string? FindProfile(string root, string preferred)
    {
        var directory = Path.Combine(root, "configs");
        if (!Directory.Exists(directory)) return null;

        var files = Directory.GetFiles(directory, "*.yaml", SearchOption.AllDirectories)
            .Where(path => path.Contains(Path.DirectorySeparatorChar + "profiles" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (files.Length == 0) return null;

        return files.FirstOrDefault(path =>
            string.Equals(Path.GetFileNameWithoutExtension(path), preferred, StringComparison.OrdinalIgnoreCase)) ?? files[0];
    }

    private static string? FindCore(string root)
    {
        foreach (var name in new[] { "mihomo.exe", "mihomo-windows-amd64-compatible.exe" })
        {
            var path = Path.Combine(root, "core", name);
            if (File.Exists(path)) return path;
        }
        return null;
    }

    private static void Write(string path, List<string> lines)
    {
        var full = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        File.WriteAllLines(full, lines, new UTF8Encoding(false));
    }
}
