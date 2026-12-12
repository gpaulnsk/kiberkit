using System.Net;
using System.Text;
using Kiberkit.Core.Diagnostics;

namespace Kiberkit.Tests;

public sealed class DiagnosticsTests
{
    [Fact]
    public async Task RunAsync_probes_proxy_and_direct_and_measures_dns()
    {
        using var proxy = Client(HttpStatusCode.OK);
        using var direct = Client(HttpStatusCode.NoContent);
        var runner = new DiagnosticsRunner(proxy, direct);

        var report = await runner.RunAsync("http://localhost/health", route: "VPS", exitIp: "192.0.2.10", clientVersion: "0.2.0");

        Assert.Equal("http://localhost/health", report.Url);
        Assert.Equal(200, report.Proxy!.Http);
        Assert.Equal(204, report.Direct!.Http);
        Assert.True(report.Proxy.Time >= 0);
        Assert.NotNull(report.DnsMs);
        Assert.Equal("VPS", report.Route);
        Assert.Equal("192.0.2.10", report.ExitIp);
        Assert.Equal("0.2.0", report.ClientVersion);
    }

    [Fact]
    public async Task RunAsync_reports_network_failure_without_throwing()
    {
        using var proxy = Client(HttpStatusCode.OK);
        using var direct = new HttpClient(new ThrowingHandler());
        var runner = new DiagnosticsRunner(proxy, direct);

        var report = await runner.RunAsync("http://localhost/");

        Assert.Equal(200, report.Proxy!.Http);
        Assert.Equal(0, report.Direct!.Http);
        Assert.Equal("HttpRequestException", report.Direct.Error);
    }

    [Fact]
    public async Task RunAsync_rejects_non_http_url()
    {
        using var proxy = Client(HttpStatusCode.OK);
        using var direct = Client(HttpStatusCode.OK);
        var runner = new DiagnosticsRunner(proxy, direct);

        await Assert.ThrowsAsync<ArgumentException>(() => runner.RunAsync("file:///etc/hosts"));
    }

    private static HttpClient Client(HttpStatusCode code) =>
        new(new StubHandler(() => new HttpResponseMessage(code) { Content = new StringContent("ok", Encoding.UTF8) }));

    private sealed class StubHandler(Func<HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(responder());
    }

    private sealed class ThrowingHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            throw new HttpRequestException("simulated network failure");
    }
}
