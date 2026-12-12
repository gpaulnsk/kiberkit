using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using Kiberkit.Core.Enrollment;

namespace Kiberkit.Core.Diagnostics;

/// <summary>Measures one HTTP request; failures are reported as http=0 with an error name.</summary>
public static class HttpProbe
{
    public static async Task<ProbeResult> ProbeAsync(HttpClient client, Uri url, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(url);

        var stopwatch = Stopwatch.StartNew();
        try
        {
            using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false);
            stopwatch.Stop();
            return new ProbeResult
            {
                Http = (int)response.StatusCode,
                Time = Math.Round(stopwatch.Elapsed.TotalSeconds, 3),
            };
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or SocketException)
        {
            stopwatch.Stop();
            return new ProbeResult
            {
                Http = 0,
                Time = Math.Round(stopwatch.Elapsed.TotalSeconds, 3),
                Error = ex.GetType().Name,
            };
        }
    }
}

/// <summary>Measures name resolution time in milliseconds.</summary>
public static class DnsProbe
{
    public static async Task<int?> MeasureAsync(string host, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(host)) return null;

        var stopwatch = Stopwatch.StartNew();
        try
        {
            await Dns.GetHostAddressesAsync(host, ct).ConfigureAwait(false);
            stopwatch.Stop();
            return (int)stopwatch.ElapsedMilliseconds;
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (SocketException)
        {
            return null;
        }
    }
}

/// <summary>
/// Runs the diagnostics from the PowerShell client: the same URL through the
/// proxy and directly, plus DNS timing. The HTTP clients are supplied by the
/// platform layer (proxy-aware client and a direct client).
/// </summary>
public sealed class DiagnosticsRunner
{
    private readonly HttpClient _proxy;
    private readonly HttpClient _direct;

    public DiagnosticsRunner(HttpClient proxy, HttpClient direct)
    {
        _proxy = proxy ?? throw new ArgumentNullException(nameof(proxy));
        _direct = direct ?? throw new ArgumentNullException(nameof(direct));
    }

    public async Task<DiagnosticReport> RunAsync(
        string url,
        string? route = null,
        string? exitIp = null,
        string? clientVersion = null,
        CancellationToken ct = default)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
            throw new ArgumentException("absolute http(s) url is required", nameof(url));

        var proxyTask = HttpProbe.ProbeAsync(_proxy, uri, ct);
        var directTask = HttpProbe.ProbeAsync(_direct, uri, ct);
        var dnsTask = DnsProbe.MeasureAsync(uri.Host, ct);
        await Task.WhenAll(proxyTask, directTask, dnsTask).ConfigureAwait(false);

        return new DiagnosticReport
        {
            Url = url,
            Proxy = await proxyTask.ConfigureAwait(false),
            Direct = await directTask.ConfigureAwait(false),
            DnsMs = await dnsTask.ConfigureAwait(false),
            Route = route,
            ExitIp = exitIp,
            ClientVersion = clientVersion,
        };
    }
}
