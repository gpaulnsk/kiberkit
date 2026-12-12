using System.Net;
using System.Text;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Profiles;

namespace Kiberkit.Tests;

public sealed class EnrollmentServiceTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "kk-service-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private EnrollmentService CreateService(Func<HttpRequestMessage, HttpResponseMessage> responder)
    {
        var http = new HttpClient(new StubHandler(responder));
        var client = new EnrollmentClient(http, new Uri("https://example.test"));
        var store = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        return new EnrollmentService(client, store, new ProfileInstaller(_root));
    }

    [Fact]
    public async Task StartAsync_saves_pending_state()
    {
        var service = CreateService(_ => Json(HttpStatusCode.Created,
            """{"request_id":"req_1","pending_token":"ptok","status":"pending"}"""));

        var state = await service.StartAsync("client7", "machine-1", "PUBKEY");

        Assert.Equal("req_1", state.RequestId);
        Assert.Equal("ptok", state.PendingToken);

        var loaded = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json")).Load();
        Assert.NotNull(loaded);
        Assert.Equal("req_1", loaded!.RequestId);
        Assert.Equal("client7", loaded.Name);
    }

    [Fact]
    public async Task PollAsync_installs_profile_when_approved()
    {
        var service = CreateService(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/v2/request" => Json(HttpStatusCode.Created,
                """{"request_id":"req_1","pending_token":"ptok","status":"pending"}"""),
            _ => Json(HttpStatusCode.OK,
                """{"status":"approved","profile_id":"profile-req_1","device_token":"dtok","profile":"proxies: []\n"}"""),
        });

        await service.StartAsync("client7", "machine-1", "PUBKEY");
        var result = await service.PollAsync();

        Assert.True(result.Installed);
        Assert.Equal("approved", result.Status);
        Assert.NotNull(result.Install);
        Assert.Equal("client7", result.Install!.Name);
        Assert.True(File.Exists(result.Install.YamlPath));
        Assert.Equal("dtok", File.ReadAllText(result.Install.DeviceTokenPath!));
    }

    [Fact]
    public async Task PollAsync_keeps_state_when_still_pending()
    {
        var service = CreateService(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/v2/request" => Json(HttpStatusCode.Created,
                """{"request_id":"req_1","pending_token":"ptok","status":"pending"}"""),
            _ => Json(HttpStatusCode.OK, """{"status":"pending"}"""),
        });

        await service.StartAsync("client7", "machine-1", "PUBKEY");
        var result = await service.PollAsync();

        Assert.False(result.Installed);
        Assert.Equal("pending", result.Status);
        Assert.False(File.Exists(Path.Combine(_root, "configs", "client7", "profiles", "client7.yaml")));
    }

    [Fact]
    public async Task PollAsync_without_state_throws()
    {
        var service = CreateService(_ => Json(HttpStatusCode.OK, "{}"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => service.PollAsync());
    }

    private static HttpResponseMessage Json(HttpStatusCode code, string body) =>
        new(code) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(responder(request));
    }
}
