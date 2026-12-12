using System.Diagnostics;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Kiberkit.Core.Windows.Net;

namespace Kiberkit.Core.Windows.Core;

public sealed record MihomoRunResult(int Pid, string Version, string Secret, string RuntimePath);

public sealed record MihomoStatus(bool Running, int Pid, bool ProxyListening);

/// <summary>
/// Start/stop of the mihomo core, mirroring Start-MiniCore/Stop-MiniCore:
/// pid file, log rotation, API readiness, then waiting for the proxy ports.
/// </summary>
public sealed class MihomoProcess : IDisposable
{
    private readonly string _dataDir;
    private readonly string _logsDir;
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(3) };
    private Process? _started;

    public MihomoProcess(string root)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        _dataDir = Path.Combine(root, "data");
        _logsDir = Path.Combine(root, "logs");
    }

    public string PidFile => Path.Combine(_dataDir, "mihomo.pid");

    public async Task<MihomoRunResult> StartAsync(
        string exePath,
        string runtimePath,
        int proxyPort,
        int dnsPort,
        int apiPort,
        string secret,
        CancellationToken ct = default)
    {
        if (!File.Exists(exePath)) throw new InvalidOperationException("mihomo.exe not found: " + exePath);
        Directory.CreateDirectory(_dataDir);
        Directory.CreateDirectory(_logsDir);

        foreach (var port in new[] { proxyPort, dnsPort, apiPort })
        {
            if (!NetworkPorts.IsFree(port)) throw new InvalidOperationException("port busy: " + port);
        }

        var outLog = Path.Combine(_logsDir, "mihomo.out.log");
        var errLog = Path.Combine(_logsDir, "mihomo.err.log");
        Rotate(outLog);
        Rotate(errLog);

        var startInfo = new ProcessStartInfo(exePath)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        startInfo.ArgumentList.Add("-d");
        startInfo.ArgumentList.Add(_dataDir);
        startInfo.ArgumentList.Add("-f");
        startInfo.ArgumentList.Add(runtimePath);

        var process = new Process { StartInfo = startInfo };
        if (!process.Start()) throw new InvalidOperationException("cannot start mihomo");
        _started = process;

        _ = PumpAsync(process.StandardOutput, outLog);
        _ = PumpAsync(process.StandardError, errLog);
        File.WriteAllText(PidFile, process.Id.ToString(), Encoding.ASCII);

        string? version = null;
        var deadline = DateTime.UtcNow.AddSeconds(25);
        while (DateTime.UtcNow < deadline)
        {
            if (process.HasExited) break;
            try
            {
                version = await GetVersionAsync(apiPort, secret, ct).ConfigureAwait(false);
                break;
            }
            catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException)
            {
                await Task.Delay(400, ct).ConfigureAwait(false);
            }
        }

        if (version is null)
        {
            Kill(process);
            process.Dispose();
            _started = null;
            File.Delete(PidFile);
            throw new InvalidOperationException("core did not start: " + Tail(errLog, outLog));
        }

        var portsReady = false;
        var portDeadline = DateTime.UtcNow.AddSeconds(15);
        while (DateTime.UtcNow < portDeadline)
        {
            if (NetworkPorts.IsListening(proxyPort) && NetworkPorts.IsListening(dnsPort))
            {
                portsReady = true;
                break;
            }
            await Task.Delay(200, ct).ConfigureAwait(false);
        }

        if (!portsReady)
        {
            Kill(process);
            process.Dispose();
            _started = null;
            File.Delete(PidFile);
            throw new InvalidOperationException("proxy ports did not open");
        }

        return new MihomoRunResult(process.Id, version, secret, runtimePath);
    }

    public bool Stop(string coreDir)
    {
        var orphans = StopOrphans(coreDir);
        if (!File.Exists(PidFile)) return orphans > 0;
        if (!int.TryParse(File.ReadAllText(PidFile).Trim(), out var pid) || pid <= 0)
        {
            File.Delete(PidFile);
            return orphans > 0;
        }

        Process? process = null;
        try
        {
            process = Process.GetProcessById(pid);
        }
        catch (ArgumentException)
        {
        }

        if (process is null)
        {
            File.Delete(PidFile);
            return orphans > 0;
        }

        if (!process.ProcessName.StartsWith("mihomo", StringComparison.OrdinalIgnoreCase))
        {
            File.Delete(PidFile);
            return orphans > 0;
        }

        try
        {
            process.Kill(entireProcessTree: true);
            process.WaitForExit(5000);
        }
        catch (InvalidOperationException)
        {
        }

        File.Delete(PidFile);
        _started?.Dispose();
        _started = null;
        return true;
    }

    public MihomoStatus GetStatus(int proxyPort)
    {
        var pid = 0;
        if (File.Exists(PidFile) && int.TryParse(File.ReadAllText(PidFile).Trim(), out var parsed)) pid = parsed;

        var running = false;
        if (pid > 0)
        {
            try
            {
                using var process = Process.GetProcessById(pid);
                running = process.ProcessName.StartsWith("mihomo", StringComparison.OrdinalIgnoreCase);
            }
            catch (ArgumentException)
            {
            }
        }

        return new MihomoStatus(running, pid, NetworkPorts.IsListening(proxyPort));
    }

    private async Task<string> GetVersionAsync(int apiPort, string secret, CancellationToken ct)
    {
        using var message = new HttpRequestMessage(HttpMethod.Get, $"http://127.0.0.1:{apiPort}/version");
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", secret);
        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        using var document = JsonDocument.Parse(body);
        return document.RootElement.TryGetProperty("version", out var version) ? version.GetString() ?? "?" : "?";
    }

    private static int StopOrphans(string coreDir)
    {
        var stopped = 0;
        foreach (var process in Process.GetProcessesByName("mihomo"))
        {
            try
            {
                var path = process.MainModule?.FileName;
                if (path is not null && path.StartsWith(coreDir, StringComparison.OrdinalIgnoreCase))
                {
                    process.Kill();
                    stopped++;
                }
            }
            catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception)
            {
            }
            finally
            {
                process.Dispose();
            }
        }
        return stopped;
    }

    private static void Kill(Process process)
    {
        try
        {
            if (!process.HasExited) process.Kill(entireProcessTree: true);
            process.WaitForExit(3000);
        }
        catch (InvalidOperationException)
        {
        }
    }

    private static void Rotate(string path)
    {
        try
        {
            var info = new FileInfo(path);
            if (info.Exists && info.Length > 5 * 1024 * 1024) File.Move(path, path + ".1", overwrite: true);
        }
        catch (IOException)
        {
        }
    }

    private static async Task PumpAsync(StreamReader reader, string path)
    {
        try
        {
            await using var stream = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.ReadWrite);
            await using var writer = new StreamWriter(stream, Encoding.UTF8);
            while (await reader.ReadLineAsync().ConfigureAwait(false) is { } line)
            {
                await writer.WriteLineAsync(line).ConfigureAwait(false);
                await writer.FlushAsync().ConfigureAwait(false);
            }
        }
        catch (IOException)
        {
        }
    }

    private static string Tail(string first, string second)
    {
        foreach (var path in new[] { first, second })
        {
            try
            {
                if (!File.Exists(path)) continue;
                var lines = File.ReadLines(path).TakeLast(8).ToArray();
                if (lines.Length > 0) return string.Join(" | ", lines);
            }
            catch (IOException)
            {
            }
        }
        return string.Empty;
    }

    public void Dispose()
    {
        _started?.Dispose();
        _http.Dispose();
    }
}
