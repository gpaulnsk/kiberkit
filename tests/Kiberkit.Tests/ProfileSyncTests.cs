using System.Net;
using System.Text;
using System.Text.Json;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Tests;

public sealed class ProfileSyncTests : IDisposable
{
    private const string Pin = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    private const string OldProfile = "mixed-port: 7890\nproxies: []\nrules:\n  - MATCH,DIRECT\n";
    private const string NewProfile = "mixed-port: 7890\nproxies:\n  - name: VPS\nrules:\n  - RULE-SET,category-geoblock-ru,ChatGPT-Швеция\n";
    private readonly string _root = Path.Combine(Path.GetTempPath(), "kk-psync-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    [Fact]
    public async Task CheckAndApply_when_unchanged_does_not_touch_profile()
    {
        var yaml = WriteProfile(OldProfile);
        var oldSha = ProfileSync.ComputeSha256(OldProfile);
        string? sentBody = null;
        var factory = Factory((_, body) =>
        {
            sentBody = body;
            return Json(HttpStatusCode.OK,
                JsonSerializer.Serialize(new { ok = true, profile_sha256 = oldSha, changed = false }));
        });

        var result = await ProfileSync.CheckAndApplyAsync(_root, "client1", yaml, "dtok", null, factory);

        Assert.False(result.Changed);
        Assert.False(result.Updated);
        Assert.Equal(oldSha, result.ProfileSha256);
        Assert.Equal(OldProfile, File.ReadAllText(yaml));
        Assert.False(File.Exists(yaml + ".bak"));
        Assert.Contains(oldSha, sentBody);
    }

    [Fact]
    public async Task CheckAndApply_downloads_and_atomically_replaces_changed_profile()
    {
        var yaml = WriteProfile(OldProfile);
        var tokenPath = Path.Combine(_root, "configs", "client1", "device-token.txt");
        var newSha = ProfileSync.ComputeSha256(NewProfile);
        var factory = Factory((request, body) =>
        {
            Assert.Equal("/api/v2/client/profile", request.RequestUri!.AbsolutePath);
            Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
            Assert.Equal("dtok", request.Headers.Authorization.Parameter);
            Assert.Contains(ProfileSync.ComputeSha256(OldProfile), body);
            var json = JsonSerializer.Serialize(new { ok = true, profile_sha256 = newSha, changed = true, profile = NewProfile });
            return Json(HttpStatusCode.OK, json);
        });

        var result = await ProfileSync.CheckAndApplyAsync(_root, "client1", yaml, "dtok", null, factory);

        Assert.True(result.Changed);
        Assert.True(result.Updated);
        Assert.Equal(newSha, result.ProfileSha256);
        Assert.Equal(Path.GetFullPath(yaml) + ".bak", Path.GetFullPath(result.BackupPath!));
        Assert.Equal(NewProfile, File.ReadAllText(yaml, Encoding.UTF8));
        Assert.Equal(OldProfile, File.ReadAllText(yaml + ".bak", Encoding.UTF8));
        Assert.Equal("dtok", File.ReadAllText(tokenPath, Encoding.UTF8));
        Assert.False(File.Exists(yaml + ".new"));
    }

    [Fact]
    public async Task CheckAndApply_rejects_hash_mismatch_and_keeps_old_profile()
    {
        var yaml = WriteProfile(OldProfile);
        var badSha = ProfileSync.ComputeSha256("not the returned profile");
        var factory = Factory((_, _) => Json(HttpStatusCode.OK,
            JsonSerializer.Serialize(new { ok = true, profile_sha256 = badSha, changed = true, profile = NewProfile })));

        await Assert.ThrowsAsync<EnrollmentException>(() =>
            ProfileSync.CheckAndApplyAsync(_root, "client1", yaml, "dtok", null, factory));

        Assert.Equal(OldProfile, File.ReadAllText(yaml));
        Assert.False(File.Exists(yaml + ".bak"));
        Assert.False(File.Exists(yaml + ".new"));
    }

    [Fact]
    public async Task CheckAndApply_rejects_changed_response_without_profile_body()
    {
        var yaml = WriteProfile(OldProfile);
        var factory = Factory((_, _) => Json(HttpStatusCode.OK,
            JsonSerializer.Serialize(new { ok = true, profile_sha256 = ProfileSync.ComputeSha256(NewProfile), changed = true })));

        await Assert.ThrowsAsync<EnrollmentException>(() =>
            ProfileSync.CheckAndApplyAsync(_root, "client1", yaml, "dtok", null, factory));

        Assert.Equal(OldProfile, File.ReadAllText(yaml));
    }

    private string WriteProfile(string text)
    {
        var dir = Path.Combine(_root, "configs", "client1", "profiles");
        Directory.CreateDirectory(dir);
        var path = Path.Combine(dir, "client1.yaml");
        File.WriteAllText(path, text, new UTF8Encoding(false));
        File.WriteAllText(Path.Combine(_root, "configs", "client1", "device-token.txt"), "dtok", new UTF8Encoding(false));
        ClientControlUrl.WriteConnection(_root, "client1", "https://192.0.2.10:8443", Pin);
        return path;
    }

    private static Func<Uri, string, EnrollmentClient> Factory(Func<HttpRequestMessage, string, HttpResponseMessage> responder) =>
        (uri, pin) =>
        {
            Assert.Equal("https://192.0.2.10:8443/", uri.AbsoluteUri);
            Assert.Equal(Pin, pin);
            return new EnrollmentClient(new HttpClient(new CaptureHandler(responder)), uri);
        };

    private static HttpResponseMessage Json(HttpStatusCode code, string body) =>
        new(code) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private sealed class CaptureHandler(Func<HttpRequestMessage, string, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var body = request.Content is null ? string.Empty : await request.Content.ReadAsStringAsync(cancellationToken);
            return responder(request, body);
        }
    }
}
