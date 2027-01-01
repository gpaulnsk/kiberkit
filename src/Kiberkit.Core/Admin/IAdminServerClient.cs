using System.Text;
using System.Text.Json.Serialization;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Admin;

/// <summary>Common admin transport surface for SSH (Windows) and HTTP API (Android/Windows).</summary>
public interface IAdminServerClient
{
    Task<AdminServerStatus> GetStatusAsync(CancellationToken ct = default);
    Task<IReadOnlyList<AdminRequestItem>> GetRequestsAsync(CancellationToken ct = default);
    Task<IReadOnlyList<AdminClientItem>> GetClientsAsync(CancellationToken ct = default);
    Task<IReadOnlyList<AdminReportItem>> GetReportsAsync(CancellationToken ct = default);
    Task<AdminReportResult> SendReportAsync(string url, AdminReportProbes? probes = null, CancellationToken ct = default);
    Task<ControlActionResult> ApproveAsync(string id, int? slot = null, CancellationToken ct = default);
    Task<ControlActionResult> RejectAsync(string id, CancellationToken ct = default);
    Task<ControlActionResult> ReprofileAsync(string id, CancellationToken ct = default);
    Task<ControlActionResult> RevokeClientAsync(string id, CancellationToken ct = default);
    Task<ClientExport> ExportClientAsync(string id, CancellationToken ct = default);
    Task<ClientImportResult> ImportClientAsync(ClientImportRequest request, CancellationToken ct = default);
    Task<AdminServerStatus> RotateTlsAsync(CancellationToken ct = default);
    Task<AdminServerStatus> SetAutoApproveAsync(bool enabled, CancellationToken ct = default);
}

public sealed class ServerProfile
{
    public string Id { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Host { get; set; } = string.Empty;
    public int SshPort { get; set; } = 22;
    public string SshUser { get; set; } = "root";
    public string SshKeyPath { get; set; } = string.Empty;
    public string ControlUrl { get; set; } = string.Empty;
    public string TlsPin { get; set; } = string.Empty;
    public string RemoteDir { get; set; } = "/opt/kiberkit-control";
    public string Description { get; set; } = string.Empty;
    [JsonIgnore] public bool IsDraft { get; set; }

    public static ServerProfile Normalize(ServerProfile? profile)
    {
        profile ??= new ServerProfile();
        profile.Id = string.IsNullOrWhiteSpace(profile.Id) ? Guid.NewGuid().ToString("N")[..12] : profile.Id.Trim();
        profile.Name = string.IsNullOrWhiteSpace(profile.Name) ? profile.Host?.Trim() ?? "Сервер" : profile.Name.Trim();
        profile.Host = profile.Host?.Trim() ?? string.Empty;
        if (profile.SshPort is < 1 or > 65535) profile.SshPort = 22;
        profile.SshUser = string.IsNullOrWhiteSpace(profile.SshUser) ? "root" : profile.SshUser.Trim();
        profile.SshKeyPath = profile.SshKeyPath?.Trim() ?? string.Empty;
        profile.ControlUrl = (profile.ControlUrl ?? string.Empty).Trim().TrimEnd('/');
        profile.TlsPin = (profile.TlsPin ?? string.Empty).Trim().ToLowerInvariant();
        var remoteDir = string.IsNullOrWhiteSpace(profile.RemoteDir) ? "/opt/kiberkit-control" : profile.RemoteDir.Trim().TrimEnd('/');
        profile.RemoteDir = System.Text.RegularExpressions.Regex.IsMatch(remoteDir, "^/[A-Za-z0-9_./-]+$") ? remoteDir : "/opt/kiberkit-control";
        profile.Description = profile.Description?.Trim() ?? string.Empty;
        return profile;
    }
}

public sealed class ServersDocument
{
    public string ActiveServerId { get; set; } = string.Empty;
    public List<ServerProfile> Servers { get; set; } = [];

    public static ServersDocument Normalize(ServersDocument? doc)
    {
        doc ??= new ServersDocument();
        doc.Servers = (doc.Servers ?? []).Where(s => s is not null).Select(ServerProfile.Normalize).ToList();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        doc.Servers = doc.Servers.Where(s => seen.Add(s.Id)).ToList();
        if (doc.Servers.Count > 0 && !doc.Servers.Any(s => string.Equals(s.Id, doc.ActiveServerId, StringComparison.OrdinalIgnoreCase)))
            doc.ActiveServerId = doc.Servers[0].Id;
        if (doc.Servers.Count == 0) doc.ActiveServerId = string.Empty;
        return doc;
    }
}

public sealed class ServerRegistryStore
{
    public string FilePath { get; }

    public ServerRegistryStore(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) throw new ArgumentException("file path is required", nameof(filePath));
        FilePath = filePath;
    }

    public ServersDocument Load(AdminSettings? legacy = null)
    {
        if (File.Exists(FilePath))
        {
            try
            {
                var doc = System.Text.Json.JsonSerializer.Deserialize<ServersDocument>(File.ReadAllText(FilePath), KkJson.Options);
                var normalized = ServersDocument.Normalize(doc);
                if (normalized.Servers.Count > 0) return normalized;
            }
            catch (Exception ex) when (ex is System.Text.Json.JsonException or IOException)
            {
            }
        }

        var host = AdminSettings.Normalize(legacy).VpsHost;
        var server = ServerProfile.Normalize(new ServerProfile
        {
            Id = "default",
            Name = "Основной сервер",
            Host = host,
            SshUser = legacy?.SshUser ?? "root",
            ControlUrl = "https://kiberkit.duckdns.org",
        });
        return new ServersDocument { ActiveServerId = server.Id, Servers = [server] };
    }

    public void Save(ServersDocument document)
    {
        var normalized = ServersDocument.Normalize(document);
        var dir = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        var json = System.Text.Json.JsonSerializer.Serialize(normalized, KkJson.Indented);
        var tmp = FilePath + ".tmp";
        File.WriteAllText(tmp, json, new UTF8Encoding(false));
        File.Move(tmp, FilePath, overwrite: true);
    }
}
