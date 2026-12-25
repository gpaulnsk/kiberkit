using System.Net;
using System.Net.Http.Headers;
using System.Text;
using Kiberkit.Core.Enrollment;

namespace Kiberkit.Tests;

public sealed class EnrollmentClientTests
{
    [Fact]
    public async Task RequestAsync_posts_snake_case_body_and_parses_response()
    {
        var handler = new StubHandler(_ => Json(HttpStatusCode.Created, """
            {"request_id":"req_abc","pending_token":"ptok","status":"pending","expires_at":"2026-12-12T10:00:00Z"}
            """));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        var response = await client.RequestAsync(new EnrollmentRequest
        {
            Name = "client7",
            MachineId = "machine-1",
            PublicKey = "PUBLIC_KEY_BASE64=",
            Os = "Windows 11",
            ClientVersion = "0.2.0",
        });

        Assert.Equal("req_abc", response.RequestId);
        Assert.Equal("ptok", response.PendingToken);
        Assert.Equal("pending", response.Status);
        Assert.Equal("2026-12-12T10:00:00Z", response.ExpiresAt);

        var request = Assert.IsType<HttpRequestMessage>(handler.Request);
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Equal("/api/v2/request", request.RequestUri!.AbsolutePath);
        Assert.Contains("\"machine_id\":\"machine-1\"", handler.Body);
        Assert.Contains("\"public_key\":\"PUBLIC_KEY_BASE64=\"", handler.Body);
        Assert.Contains("\"client_version\":\"0.2.0\"", handler.Body);
    }

    [Fact]
    public async Task RequestAsync_surfaces_server_error_on_conflict()
    {
        var handler = new StubHandler(_ => Json(HttpStatusCode.Conflict, """{"error":"public key already active"}"""));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        var exception = await Assert.ThrowsAsync<EnrollmentException>(() =>
            client.RequestAsync(new EnrollmentRequest { Name = "client7", PublicKey = "KEY" }));

        Assert.Equal(HttpStatusCode.Conflict, exception.StatusCode);
        Assert.Equal("public key already active", exception.ServerError);
    }

    [Fact]
    public async Task GetStatusAsync_sends_bearer_and_parses_approved_profile()
    {
        var handler = new StubHandler(_ => Json(HttpStatusCode.OK, """
            {"status":"approved","profile_id":"profile-req_abc","device_token":"dtok","profile":"proxies:\n  - private-key: __KK_LOCAL_KEY__\n"}
            """));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        var status = await client.GetStatusAsync(new EnrollmentState
        {
            RequestId = "req_abc",
            PendingToken = "ptok",
            Name = "client7",
        });

        Assert.True(status.IsApproved);
        Assert.Equal("dtok", status.DeviceToken);
        Assert.Contains("__KK_LOCAL_KEY__", status.Profile);

        var request = Assert.IsType<HttpRequestMessage>(handler.Request);
        Assert.Equal("/api/v2/request/req_abc", request.RequestUri!.AbsolutePath);
        Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
        Assert.Equal("ptok", request.Headers.Authorization.Parameter);
    }

    [Fact]
    public async Task GetStatusAsync_requires_state_tokens()
    {
        using var http = new HttpClient(new StubHandler(_ => Json(HttpStatusCode.OK, "{}")));
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        await Assert.ThrowsAsync<ArgumentException>(() => client.GetStatusAsync(new EnrollmentState { RequestId = "req_abc" }));
    }

    [Fact]
    public async Task SendStateAsync_posts_machine_state_with_bearer()
    {
        var handler = new StubHandler(_ => Json(HttpStatusCode.OK, """{"ok":true}"""));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        await client.SendStateAsync("dtok", new ClientState
        {
            MachineId = "machine-1",
            ClientVersion = "0.2.0",
            ProfileId = "profile-req_abc",
        });

        var request = Assert.IsType<HttpRequestMessage>(handler.Request);
        Assert.Equal("/api/v2/state", request.RequestUri!.AbsolutePath);
        Assert.Equal("dtok", request.Headers.Authorization!.Parameter);
        Assert.Contains("\"machine_id\":\"machine-1\"", handler.Body);
        Assert.Contains("\"profile_id\":\"profile-req_abc\"", handler.Body);
    }

    [Fact]
    public async Task SendReportAsync_posts_probe_results_and_reads_route()
    {
        var handler = new StubHandler(_ => Json(HttpStatusCode.OK,
            """{"ok":true,"route":"VPS","result":"VPS · HTTP 200  0.13s","rule":"DOMAIN-SUFFIX,example.com,ChatGPT-Швеция","rule_status":"added"}"""));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        var ack = await client.SendReportAsync("dtok", new DiagnosticReport
        {
            Url = "https://example.com/",
            Proxy = new ProbeResult { Http = 200, Time = 0.42 },
            Direct = new ProbeResult { Http = 200, Time = 0.31 },
            DnsMs = 120,
            Route = "VPS",
            ExitIp = "192.0.2.10",
            ClientVersion = "0.2.0",
        });

        var request = Assert.IsType<HttpRequestMessage>(handler.Request);
        Assert.Equal("/api/v2/report", request.RequestUri!.AbsolutePath);
        Assert.Contains("\"http\":200", handler.Body);
        Assert.Contains("\"time\":0.42", handler.Body);
        Assert.Contains("\"dns_ms\":120", handler.Body);
        Assert.Equal("VPS", ack.Route);
        Assert.Equal("added", ack.RuleStatus);
        Assert.Contains("HTTP 200", ack.Result);
    }

    [Fact]
    public async Task GetProfileUpdateAsync_posts_hash_and_parses_changed_profile()
    {
        const string sha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        var handler = new StubHandler(_ => Json(HttpStatusCode.OK,
            "{\"ok\":true,\"profile_sha256\":\"" + sha + "\",\"changed\":true,\"profile\":\"proxies: []\\nrules: []\\n\"}"));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        var response = await client.GetProfileUpdateAsync("dtok", sha);

        Assert.True(response.Ok);
        Assert.True(response.Changed);
        Assert.Equal(sha, response.ProfileSha256);
        Assert.Contains("rules: []", response.Profile);
        var request = Assert.IsType<HttpRequestMessage>(handler.Request);
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Equal("/api/v2/client/profile", request.RequestUri!.AbsolutePath);
        Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
        Assert.Equal("dtok", request.Headers.Authorization.Parameter);
        Assert.Contains("\"profile_sha256\":\"" + sha + "\"", handler.Body);
    }

    [Fact]
    public async Task SendStateAsync_rejects_empty_token()
    {
        using var http = new HttpClient(new StubHandler(_ => Json(HttpStatusCode.OK, "{}")));
        var client = new EnrollmentClient(http, new Uri("https://example.test"));

        await Assert.ThrowsAsync<ArgumentException>(() =>
            client.SendStateAsync(" ", new ClientState { MachineId = "m" }));
    }

    private static HttpResponseMessage Json(HttpStatusCode code, string body) =>
        new(code) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        public HttpRequestMessage? Request { get; private set; }
        public string? Body { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Request = request;
            Body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
            return responder(request);
        }
    }
}
