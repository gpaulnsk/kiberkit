using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using Kiberkit.Core.Update;

namespace Kiberkit.Tests;

public sealed class UpdateTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "kk-update-tests-" + Guid.NewGuid().ToString("N"));

    public UpdateTests() => Directory.CreateDirectory(_dir);

    public void Dispose()
    {
        try { Directory.Delete(_dir, recursive: true); } catch (IOException) { }
    }

    [Theory]
    [InlineData("0.1.0", "0.3.0", 1)]
    [InlineData("0.3.0", "0.3.0", 0)]
    [InlineData("0.4.0", "0.3.0", -1)]
    public void CompareVersions_orders_correctly(string local, string remote, int expected)
    {
        Assert.Equal(expected, UpdateService.CompareVersions(local, remote));
    }

    [Fact]
    public async Task FetchManifest_parses_fields()
    {
        using var http = new HttpClient(new StubHandler(_ => Json("""
            {"version":"0.3.0","url":"https://example.test/pkg.zip","sha256":"0000000000000000000000000000000000000000000000000000000000000000"}
            """)));
        var service = new UpdateService(http, new Uri("https://example.test/latest.json"));

        var manifest = await service.FetchManifestAsync();

        Assert.Equal("0.3.0", manifest.Version);
        Assert.Equal("https://example.test/pkg.zip", manifest.Url);
    }

    [Fact]
    public async Task FetchManifest_rejects_insecure_package_url()
    {
        using var http = new HttpClient(new StubHandler(_ => Json("""
            {"version":"0.3.0","url":"http://evil.example/pkg.zip","sha256":"AAAA"}
            """)));
        var service = new UpdateService(http, new Uri("https://example.test/latest.json"));

        await Assert.ThrowsAsync<UpdateException>(() => service.FetchManifestAsync());
    }

    [Fact]
    public async Task Download_verifies_sha256()
    {
        var bytes = Encoding.UTF8.GetBytes("package-bytes");
        var sha = Convert.ToHexString(SHA256.HashData(bytes));
        using var http = new HttpClient(new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(bytes) }));
        var service = new UpdateService(http, new Uri("https://example.test/latest.json"));
        var destination = Path.Combine(_dir, "pkg.zip");

        await service.DownloadAsync(new UpdateManifest { Version = "0.3.0", Url = "https://example.test/pkg.zip", Sha256 = sha }, destination);

        Assert.True(File.Exists(destination));
        Assert.Equal(bytes, await File.ReadAllBytesAsync(destination));
    }

    [Fact]
    public async Task Download_deletes_package_on_hash_mismatch()
    {
        using var http = new HttpClient(new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new ByteArrayContent(Encoding.UTF8.GetBytes("bad")),
        }));
        var service = new UpdateService(http, new Uri("https://example.test/latest.json"));
        var destination = Path.Combine(_dir, "pkg.zip");

        await Assert.ThrowsAsync<UpdateException>(() => service.DownloadAsync(
            new UpdateManifest { Version = "0.3.0", Url = "https://example.test/pkg.zip", Sha256 = new string('0', 64) },
            destination));

        Assert.False(File.Exists(destination));
    }

    [Fact]
    public void Apply_replaces_program_files_and_keeps_state()
    {
        var target = Path.Combine(_dir, "app");
        Directory.CreateDirectory(Path.Combine(target, "configs", "demo", "profiles"));
        File.WriteAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe"), "old-exe");
        File.WriteAllText(Path.Combine(target, "settings.json"), """{"profile":"keep"}""");
        File.WriteAllText(Path.Combine(target, "configs", "demo", "profiles", "demo.yaml"), "keep");

        var zip = MakePackage("0.3.0", subfolder: null);
        var result = new UpdateApplier().Apply(zip, target);

        Assert.Equal("0.3.0", result.Version);
        Assert.Equal("new-exe", File.ReadAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe")));
        Assert.True(File.Exists(Path.Combine(target, "lib.dll")));
        Assert.Equal("""{"profile":"keep"}""", File.ReadAllText(Path.Combine(target, "settings.json")));
        Assert.Equal("keep", File.ReadAllText(Path.Combine(target, "configs", "demo", "profiles", "demo.yaml")));

        var backupExe = Directory.GetFiles(result.BackupDirectory, "Kiberkit.Windows.Wpf.exe", SearchOption.AllDirectories).Single();
        Assert.Equal("old-exe", File.ReadAllText(backupExe));
    }

    [Fact]
    public void Apply_supports_single_root_folder_in_package()
    {
        var target = Path.Combine(_dir, "app2");
        Directory.CreateDirectory(target);
        File.WriteAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe"), "old");

        var zip = MakePackage("0.3.0", subfolder: "Kiberkit.Windows.Wpf");
        var result = new UpdateApplier().Apply(zip, target);

        Assert.Equal("0.3.0", result.Version);
        Assert.Equal("new-exe", File.ReadAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe")));
    }

    [Fact]
    public void Apply_without_marker_keeps_target_intact()
    {
        var target = Path.Combine(_dir, "app3");
        Directory.CreateDirectory(target);
        File.WriteAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe"), "old");

        var zip = Path.Combine(_dir, "bad.zip");
        using (var archive = ZipFile.Open(zip, ZipArchiveMode.Create))
        {
            using var writer = new StreamWriter(archive.CreateEntry("other.txt").Open());
            writer.Write("x");
        }

        Assert.Throws<UpdateException>(() => new UpdateApplier().Apply(zip, target));
        Assert.Equal("old", File.ReadAllText(Path.Combine(target, "Kiberkit.Windows.Wpf.exe")));
    }

    private string MakePackage(string version, string? subfolder)
    {
        var zip = Path.Combine(_dir, "pkg-" + Guid.NewGuid().ToString("N") + ".zip");
        var prefix = string.IsNullOrEmpty(subfolder) ? string.Empty : subfolder + "/";
        using var archive = ZipFile.Open(zip, ZipArchiveMode.Create);

        void Add(string name, string content)
        {
            using var writer = new StreamWriter(archive.CreateEntry(prefix + name).Open());
            writer.Write(content);
        }

        Add("Kiberkit.Windows.Wpf.exe", "new-exe");
        Add("lib.dll", "dll");
        Add("VERSION", version);
        Add("settings.json", "ignored");
        Add("configs/demo/profiles/demo.yaml", "ignored");
        return zip;
    }

    private static HttpResponseMessage Json(string body) =>
        new(HttpStatusCode.OK) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(responder(request));
    }
}
