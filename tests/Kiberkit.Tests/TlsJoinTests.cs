using System.Buffers.Binary;
using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Qr;
using Kiberkit.Core.Runtime;
using Xunit;

namespace Kiberkit.Tests;

public sealed class TlsJoinTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "kk-tls-" + Guid.NewGuid().ToString("N"));
    private const string PinA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    private const string PinB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    [Fact]
    public void CertPin_normalizes_and_validates()
    {
        var upper = PinA.ToUpperInvariant();
        Assert.Equal(PinA, CertPin.Normalize(upper));
        Assert.True(CertPin.IsValid(PinA));
        Assert.False(CertPin.IsValid("abc"));
        Assert.False(CertPin.IsValid(new string('g', 64)));
        Assert.Null(CertPin.Normalize("not-a-pin"));
    }

    [Fact]
    public void ServerJoinLink_roundtrip_and_rejects_bad_links()
    {
        var server = new Uri("https://77.221.137.215:8443");
        var link = ServerJoinLink.Build(server, PinA, "Сервер Дельта");
        Assert.StartsWith("kiberkit://enroll?", link);

        var parsed = ServerJoinLink.Parse(link);
        Assert.NotNull(parsed);
        Assert.Equal("https://77.221.137.215:8443/", parsed!.Server.AbsoluteUri);
        Assert.Equal(PinA, parsed.Pin);
        Assert.Equal("Сервер Дельта", parsed.Name);

        Assert.Null(ServerJoinLink.Parse("https://example.test"));
        Assert.Null(ServerJoinLink.Parse("kiberkit://enroll?server=ftp://example.test"));
        Assert.Null(ServerJoinLink.Parse("kiberkit://enroll?server=https%3A%2F%2Fexample.test&pin=bad"));
        Assert.Equal("https://example.test/join", ServerJoinLink.BuildJoinPageUrl(new Uri("https://example.test")));

        var share = ServerJoinLink.BuildShareLink(new Uri("https://77.221.137.215:8452"), PinA, "Delta");
        Assert.StartsWith("https://kiberkit.duckdns.org/join/", share);
        Assert.DoesNotContain("?", share);
        var token = share[(share.LastIndexOf('/') + 1)..];
        var b64 = token.Replace('-', '+').Replace('_', '/');
        b64 = b64.PadRight(b64.Length + (4 - b64.Length % 4) % 4, '=');
        Assert.Equal("https://77.221.137.215:8452|" + PinA + "|Delta", Encoding.UTF8.GetString(Convert.FromBase64String(b64)));

        var parsedShare = ServerJoinLink.Parse(share);
        Assert.NotNull(parsedShare);
        Assert.Equal("https://77.221.137.215:8452/", parsedShare!.Server.AbsoluteUri);
        Assert.Equal(PinA, parsedShare.Pin);
        Assert.Equal("Delta", parsedShare.Name);
        Assert.Null(ServerJoinLink.Parse("https://kiberkit.duckdns.org/join/windows"));
        Assert.Null(ServerJoinLink.Parse("https://kiberkit.duckdns.org/join/not_a_token"));
        Assert.Null(ServerJoinLink.Parse("https://kiberkit.duckdns.org/join/"));
    }

    [Fact]
    public void ServerJoinLinkApplier_saves_global_server_and_profile_url_wins()
    {
        var link = ServerJoinLink.Build(new Uri("https://192.0.2.10:8443"), PinA, "Delta");
        var applied = ServerJoinLinkApplier.Apply(_root, link);
        Assert.Equal(PinA, applied.Pin);

        var connection = ClientControlUrl.Resolve(null, _root, null);
        Assert.Equal("https://192.0.2.10:8443/", connection.BaseUri.AbsoluteUri);
        Assert.Equal(PinA, connection.Pin);

        ClientControlUrl.WriteConnection(_root, "client1", "https://192.0.2.10:8444", PinB);
        var profileConnection = ClientControlUrl.Resolve(null, _root, "client1");
        Assert.Equal("https://192.0.2.10:8444/", profileConnection.BaseUri.AbsoluteUri);
        Assert.Equal(PinB, profileConnection.Pin);

        ClientControlUrl.WritePin(_root, "client1", null);
        Assert.Null(ClientControlUrl.ReadPin(_root, "client1"));
    }

    [Fact]
    public void ProfileInstaller_writes_and_clears_cert_pin()
    {
        var installer = new ProfileInstaller(_root);
        var result = installer.Install("client1", "proxies: []\n", "dtok", controlUrl: "https://192.0.2.10:8443", certPin: PinA);
        Assert.Equal(PinA, result.CertPin);
        Assert.Equal(PinA, File.ReadAllText(Path.Combine(_root, "configs", "client1", "cert-pin.txt")));
        Assert.StartsWith("https://192.0.2.10:8443/", File.ReadAllText(Path.Combine(_root, "configs", "client1", "control-url.txt")));

        var publicResult = installer.Install("client1", "proxies: []\n", "dtok", controlUrl: "https://kiberkit.example.test");
        Assert.Null(publicResult.CertPin);
        Assert.False(File.Exists(Path.Combine(_root, "configs", "client1", "cert-pin.txt")));
        Assert.Throws<ArgumentException>(() => installer.Install("client2", "proxies: []\n", certPin: "bad"));
    }

    [Fact]
    public async Task EnrollmentService_poll_saves_pin_and_control_url()
    {
        var http = new HttpClient(new StubHandler(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/v2/request" => Json(HttpStatusCode.Created, """{"request_id":"req_1","pending_token":"ptok","status":"pending"}"""),
            _ => Json(HttpStatusCode.OK,
                "{\"status\":\"approved\",\"profile_id\":\"profile-req_1\",\"device_token\":\"dtok\",\"profile\":\"proxies: []\\n\",\"control_url\":\"https://192.0.2.10:8443\",\"cert_pin\":\"" + PinA + "\"}"),
        }));
        var client = new EnrollmentClient(http, new Uri("https://192.0.2.10:8443"));
        var store = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json"));
        var service = new EnrollmentService(client, store, new ProfileInstaller(_root));

        await service.StartAsync("client7", "machine-1", "PUBKEY");
        var result = await service.PollAsync();

        Assert.True(result.Installed);
        Assert.Equal(PinA, result.Install!.CertPin);
        Assert.Equal(PinA, ClientControlUrl.ReadPin(_root, "client7"));
        Assert.Equal("https://192.0.2.10:8443/", ClientControlUrl.Read(_root, "client7")!.AbsoluteUri);
        var global = new ClientServerSettingsStore(_root).Load();
        Assert.NotNull(global);
        Assert.Equal(PinA, global!.CertPin);
        Assert.Equal("https://192.0.2.10:8443", global.ServerUrl);
    }

    [Fact]
    public async Task EnrollmentClient_checkin_posts_token_and_parses_current_tls()
    {
        StubHandler? handler = null;
        handler = new StubHandler(request => Json(HttpStatusCode.OK, TlsJson("https://192.0.2.10:8444", PinB)));
        using var http = new HttpClient(handler);
        var client = new EnrollmentClient(http, new Uri("https://192.0.2.10:8443"));

        var response = await client.CheckinAsync("dtok");

        Assert.NotNull(handler.Request);
        Assert.Equal(HttpMethod.Post, handler.Request!.Method);
        Assert.Equal("/api/v2/client/checkin", handler.Request.RequestUri!.AbsolutePath);
        Assert.Equal("Bearer", handler.Request.Headers.Authorization!.Scheme);
        Assert.Equal("dtok", handler.Request.Headers.Authorization.Parameter);
        Assert.Equal("{}", handler.Body);
        Assert.Equal("2", response.Tls!.Current!.Id);
        Assert.Equal(PinB, response.Tls.Current.CertPin);
        Assert.Equal("https://192.0.2.10:8444", response.Tls.Current.Url);
    }

    [Fact]
    public async Task ServerTlsSync_switches_profile_after_verified_rotation()
    {
        const string oldUrl = "https://192.0.2.10:8443";
        const string newUrl = "https://192.0.2.10:8444";
        ClientControlUrl.WriteConnection(_root, "client1", oldUrl, PinA);
        new ClientServerSettingsStore(_root).Save(oldUrl, PinA);
        var calls = new List<(string Url, string Pin, string Path)>();

        EnrollmentClient Factory(Uri uri, string pin)
        {
            var handler = new StubHandler(request =>
            {
                var baseUrl = uri.AbsoluteUri.TrimEnd('/');
                calls.Add((baseUrl, pin, request.RequestUri!.AbsolutePath));
                if (baseUrl == oldUrl)
                {
                    return Json(HttpStatusCode.OK, TlsJson(newUrl, PinB));
                }
                if (request.RequestUri.AbsolutePath == "/api/v2/info")
                {
                    return Json(HttpStatusCode.OK, TlsJson(newUrl, PinB));
                }
                return Json(HttpStatusCode.OK, """{"ok":true}""");
            });
            return new EnrollmentClient(new HttpClient(handler), uri);
        }

        var outcome = await ServerTlsSync.CheckinAsync(_root, "client1", "dtok", null, Factory);

        Assert.True(outcome.Changed);
        Assert.Equal(newUrl, outcome.ServerUrl);
        Assert.Equal(PinB, outcome.CertPin);
        Assert.Equal(newUrl + "/", ClientControlUrl.Read(_root, "client1")!.AbsoluteUri);
        Assert.Equal(PinB, ClientControlUrl.ReadPin(_root, "client1"));
        Assert.Equal(PinB, new ClientServerSettingsStore(_root).Load()!.CertPin);
        Assert.Contains(calls, c => c.Url == oldUrl && c.Pin == PinA && c.Path == "/api/v2/client/checkin");
        Assert.Contains(calls, c => c.Url == newUrl && c.Pin == PinB && c.Path == "/api/v2/info");
        Assert.Contains(calls, c => c.Url == newUrl && c.Pin == PinB && c.Path == "/api/v2/client/checkin");
    }

    [Fact]
    public async Task ServerTlsSync_keeps_old_profile_when_new_pin_is_not_confirmed()
    {
        const string oldUrl = "https://192.0.2.10:8443";
        const string newUrl = "https://192.0.2.10:8444";
        const string wrongPin = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc";
        ClientControlUrl.WriteConnection(_root, "client1", oldUrl, PinA);
        new ClientServerSettingsStore(_root).Save(oldUrl, PinA);

        EnrollmentClient Factory(Uri uri, string pin)
        {
            var handler = new StubHandler(request =>
            {
                if (uri.AbsoluteUri.TrimEnd('/') == oldUrl)
                    return Json(HttpStatusCode.OK, TlsJson(newUrl, PinB));
                return Json(HttpStatusCode.OK, TlsJson(newUrl, wrongPin));
            });
            return new EnrollmentClient(new HttpClient(handler), uri);
        }

        await Assert.ThrowsAsync<EnrollmentException>(() =>
            ServerTlsSync.CheckinAsync(_root, "client1", "dtok", null, Factory));
        Assert.Equal(oldUrl + "/", ClientControlUrl.Read(_root, "client1")!.AbsoluteUri);
        Assert.Equal(PinA, ClientControlUrl.ReadPin(_root, "client1"));
    }

    [Fact]
    public void PinnedHttp_validates_certificate_pin()
    {
        using var rsa = RSA.Create(2048);
        var request = new CertificateRequest("CN=Kiberkit Test", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        using var cert = request.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(10));
        var pin = CertPin.FromCertificate(cert.GetRawCertData());
        Assert.NotNull(pin);
        Assert.True(PinnedHttp.ValidatePin(cert, pin));
        Assert.True(PinnedHttp.ValidatePin(cert, pin!.ToUpperInvariant()));
        Assert.False(PinnedHttp.ValidatePin(cert, PinA));
        Assert.False(PinnedHttp.ValidatePin(cert, null));
    }

    [Fact]
    public void QrCode_encodes_url_and_png()
    {
        const string text = "https://77.221.137.215:8445/join";
        var modules = QrCode.Encode(text);
        var size = modules.GetLength(0);
        Assert.InRange(size, 21, 57);
        Assert.Equal(0, (size - 21) % 4);

        // Finder patterns: 7x7 with dark outer border, light inner ring and dark 3x3 center.
        foreach (var (ox, oy) in new[] { (0, 0), (size - 7, 0), (0, size - 7) })
        {
            for (var y = 0; y < 7; y++)
            for (var x = 0; x < 7; x++)
            {
                var edge = x == 0 || x == 6 || y == 0 || y == 6;
                var center = x is >= 2 and <= 4 && y is >= 2 and <= 4;
                Assert.Equal(edge || center, modules[oy + y, ox + x]);
            }
        }

        var png = QrCode.EncodePng(text, 4, 4);
        Assert.True(png.Length > 100);
        Assert.Equal(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }, png.Take(8).ToArray());
        var expectedPixels = (size + 8) * 4;
        Assert.Equal(expectedPixels, BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(16, 4)));
        Assert.Equal(expectedPixels, BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(20, 4)));

        Assert.Equal(size, QrCode.Encode(text).GetLength(0));
        Assert.Throws<ArgumentException>(() => QrCode.Encode(new string('x', 300)));
    }

    private static HttpResponseMessage Json(HttpStatusCode code, string body) =>
        new(code) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private static string TlsJson(string url, string pin) =>
        "{\"ok\":true,\"tls\":{\"current\":{\"id\":\"2\",\"url\":\"" + url + "\",\"cert_pin\":\"" + pin + "\"}}}";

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
