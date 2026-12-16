using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Kiberkit.Core.Update;

public sealed class UpdateManifest
{
    [JsonPropertyName("version")] public string Version { get; set; } = string.Empty;
    [JsonPropertyName("url")] public string Url { get; set; } = string.Empty;
    [JsonPropertyName("sha256")] public string Sha256 { get; set; } = string.Empty;
    [JsonPropertyName("core_sha256")] public string? CoreSha256 { get; set; }
}

public sealed class UpdateException : Exception
{
    public UpdateException(string message, Exception? inner = null) : base(message, inner)
    {
    }
}

/// <summary>
/// Fetches the update manifest, compares versions and downloads the package
/// with SHA-256 verification.
/// </summary>
public sealed class UpdateService
{
    private readonly HttpClient _http;
    private readonly Uri _manifestUri;

    public UpdateService(HttpClient http, Uri manifestUri)
    {
        _http = http ?? throw new ArgumentNullException(nameof(http));
        _manifestUri = manifestUri ?? throw new ArgumentNullException(nameof(manifestUri));
        if (_manifestUri.Scheme != Uri.UriSchemeHttps &&
            _manifestUri.Host is not ("127.0.0.1" or "localhost" or "::1"))
            throw new UpdateException("manifest must use https or loopback");
    }

    public static UpdateService FromServer(HttpClient http, string server, string manifestName = "latest.json")
    {
        var baseUri = server.EndsWith('/') ? server : server + "/";
        return new UpdateService(http, new Uri(new Uri(baseUri), manifestName));
    }

    public async Task<UpdateManifest> FetchManifestAsync(CancellationToken ct = default)
    {
        using var response = await _http.GetAsync(_manifestUri, ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode)
            throw new UpdateException($"manifest HTTP {(int)response.StatusCode}");
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);

        UpdateManifest? manifest;
        try
        {
            manifest = JsonSerializer.Deserialize<UpdateManifest>(body, new JsonSerializerOptions(JsonSerializerDefaults.Web));
        }
        catch (JsonException ex)
        {
            throw new UpdateException("invalid update manifest", ex);
        }

        if (manifest is null || string.IsNullOrWhiteSpace(manifest.Version))
            throw new UpdateException("manifest has no version");
        ValidateUrl(manifest.Url);
        if (!string.IsNullOrWhiteSpace(manifest.Sha256) && manifest.Sha256.Length != 64)
            throw new UpdateException("manifest sha256 must be 64 hex characters");
        return manifest;
    }

    /// <summary>Returns 1 when remote is newer, 0 when equal, -1 when older.</summary>
    public static int CompareVersions(string local, string remote)
    {
        if (Version.TryParse(local, out var localVersion) && Version.TryParse(remote, out var remoteVersion))
            return remoteVersion.CompareTo(localVersion);
        return string.Equals(local.Trim(), remote.Trim(), StringComparison.OrdinalIgnoreCase)
            ? 0
            : Math.Sign(string.CompareOrdinal(remote.Trim(), local.Trim()));
    }

    public async Task<string> DownloadAsync(UpdateManifest manifest, string destinationPath, IProgress<double>? progress = null, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(manifest.Sha256)) throw new UpdateException("manifest has no sha256");
        if (string.IsNullOrWhiteSpace(manifest.Url)) throw new UpdateException("manifest has no url");
        ValidateUrl(manifest.Url);

        var directory = Path.GetDirectoryName(Path.GetFullPath(destinationPath));
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        var tempPath = destinationPath + ".download";
        try
        {
            using (var response = await _http.GetAsync(manifest.Url, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false))
            {
                if (!response.IsSuccessStatusCode) throw new UpdateException($"package HTTP {(int)response.StatusCode}");
                var total = response.Content.Headers.ContentLength;
                await using var source = await response.Content.ReadAsStreamAsync(ct).ConfigureAwait(false);
                await using var target = new FileStream(tempPath, FileMode.Create, FileAccess.Write, FileShare.None);
                var buffer = new byte[81920];
                long received = 0;
                int read;
                while ((read = await source.ReadAsync(buffer.AsMemory(0, buffer.Length), ct).ConfigureAwait(false)) > 0)
                {
                    await target.WriteAsync(buffer.AsMemory(0, read), ct).ConfigureAwait(false);
                    received += read;
                    if (progress is not null && total is > 0)
                        progress.Report(Math.Clamp((double)received / total.Value, 0, 1));
                }
            }

            string hash;
            using (var file = File.OpenRead(tempPath))
            {
                hash = Convert.ToHexString(await SHA256.HashDataAsync(file, ct).ConfigureAwait(false));
            }

            if (!string.Equals(hash, manifest.Sha256.Trim(), StringComparison.OrdinalIgnoreCase))
                throw new UpdateException("package sha256 mismatch");
            File.Move(tempPath, destinationPath, overwrite: true);
            return destinationPath;
        }
        catch
        {
            try { if (File.Exists(tempPath)) File.Delete(tempPath); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            throw;
        }
    }

    private static void ValidateUrl(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) throw new UpdateException("bad update url");
        if (uri.Scheme != Uri.UriSchemeHttps && uri.Host is not ("127.0.0.1" or "localhost" or "::1"))
            throw new UpdateException("update url must use https or loopback");
    }
}
