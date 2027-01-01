using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Admin;

/// <summary>admin/settings.json — same keys as the PowerShell admin.</summary>
public sealed class AdminSettings
{
    public const string DefaultVpsHost = "46.226.165.226";
    public const string DefaultSshUser = "root";

    public string VpsHost { get; set; } = DefaultVpsHost;
    public string SshUser { get; set; } = DefaultSshUser;
    public int SshPort { get; set; } = 22;
    public string SshKeyPath { get; set; } = string.Empty;
    public string RemoteDir { get; set; } = "/opt/kiberkit-control";
    public string RepoPath { get; set; } = string.Empty;
    public int ProxyPort { get; set; } = 7890;

    public static AdminSettings Normalize(AdminSettings? settings)
    {
        settings ??= new AdminSettings();
        settings.VpsHost = string.IsNullOrWhiteSpace(settings.VpsHost) ? DefaultVpsHost : settings.VpsHost.Trim();
        settings.SshUser = string.IsNullOrWhiteSpace(settings.SshUser) ? DefaultSshUser : settings.SshUser.Trim();
        if (settings.SshPort is < 1 or > 65535) settings.SshPort = 22;
        settings.SshKeyPath = settings.SshKeyPath?.Trim() ?? string.Empty;
        var remoteDir = string.IsNullOrWhiteSpace(settings.RemoteDir) ? "/opt/kiberkit-control" : settings.RemoteDir.Trim().TrimEnd('/');
        settings.RemoteDir = System.Text.RegularExpressions.Regex.IsMatch(remoteDir, "^/[A-Za-z0-9_./-]+$") ? remoteDir : "/opt/kiberkit-control";
        settings.RepoPath = settings.RepoPath?.Trim() ?? string.Empty;
        if (settings.ProxyPort is < 1 or > 65535) settings.ProxyPort = 7890;
        return settings;
    }
}

public sealed class AdminReportProbes
{
    [JsonPropertyName("direct")] public ProbeResult? Direct { get; set; }
    [JsonPropertyName("proxy")] public ProbeResult? Proxy { get; set; }
    [JsonPropertyName("warp")] public ProbeResult? Warp { get; set; }
}

public sealed class AdminReportResult
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("url")] public string? Url { get; set; }
    [JsonPropertyName("http")] public int Http { get; set; }
    [JsonPropertyName("time")] public double Time { get; set; }
    [JsonPropertyName("error")] public string? Error { get; set; }
    [JsonPropertyName("result")] public string? Result { get; set; }
    [JsonPropertyName("route")] public string? Route { get; set; }
    [JsonPropertyName("target")] public string? Target { get; set; }
    [JsonPropertyName("rule")] public string? Rule { get; set; }
    [JsonPropertyName("rule_status")] public string? RuleStatus { get; set; }
    [JsonPropertyName("rule_message")] public string? RuleMessage { get; set; }
    [JsonPropertyName("server_check")] public ProbeResult? ServerCheck { get; set; }
}

public sealed class AdminRequestItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = string.Empty;
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("machine_id")] public string? MachineId { get; set; }
    [JsonPropertyName("public_key")] public string? PublicKey { get; set; }
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("expires")] public string? Expires { get; set; }
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("approved_at")] public string? ApprovedAt { get; set; }
    [JsonPropertyName("rejected_at")] public string? RejectedAt { get; set; }
    [JsonIgnore] public string ServerId { get; set; } = string.Empty;
    [JsonIgnore] public string ServerName { get; set; } = string.Empty;

    [JsonIgnore] public bool IsPending => string.Equals(Status, "pending", StringComparison.OrdinalIgnoreCase);
    [JsonIgnore] public bool IsApproved => string.Equals(Status, "approved", StringComparison.OrdinalIgnoreCase);
    [JsonIgnore] public bool IsClosed =>
        string.Equals(Status, "rejected", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "expired", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "cancelled", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "canceled", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "revoked", StringComparison.OrdinalIgnoreCase);
    [JsonIgnore] public string StatusKind => IsPending ? "pending" : IsApproved ? "approved" : IsClosed ? "closed" : "neutral";
    [JsonIgnore] public string ServerColor => ServerColorPalette.For(ServerId, ServerName);
    [JsonIgnore] public string Details =>
        $"{Id} · слот {(Slot?.ToString() ?? "-")}" +
        (string.IsNullOrWhiteSpace(Ip) ? string.Empty : " · " + Ip) +
        (string.IsNullOrWhiteSpace(Created) ? string.Empty : "\n" + Created);
}

public sealed class AdminClientItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = string.Empty;
    [JsonPropertyName("request_id")] public string? RequestId { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("public_key")] public string? PublicKey { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("last_seen")] public string? LastSeen { get; set; }
    [JsonIgnore] public string ServerId { get; set; } = string.Empty;
    [JsonIgnore] public string ServerName { get; set; } = string.Empty;

    [JsonIgnore] public bool IsActive => string.Equals(Status, "active", StringComparison.OrdinalIgnoreCase);
    [JsonIgnore] public bool IsClosed =>
        string.Equals(Status, "revoked", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "rejected", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "expired", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "cancelled", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(Status, "canceled", StringComparison.OrdinalIgnoreCase);
    [JsonIgnore] public string StatusKind => IsActive ? "active" : IsClosed ? "closed" : "neutral";
    [JsonIgnore] public string ServerColor => ServerColorPalette.For(ServerId, ServerName);
    [JsonIgnore] public string Details =>
        (string.IsNullOrWhiteSpace(Ip) ? string.Empty : Ip) +
        (string.IsNullOrWhiteSpace(LastSeen) ? string.Empty : " · был " + LastSeen);
}

public sealed class AdminReportItem
{
    [JsonPropertyName("id")] public long Id { get; set; }
    [JsonPropertyName("request_id")] public string? RequestId { get; set; }
    [JsonPropertyName("client_id")] public string? ClientId { get; set; }
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("payload")] public JsonElement? Payload { get; set; }
    [JsonIgnore] public string ServerId { get; set; } = string.Empty;
    [JsonIgnore] public string ServerName { get; set; } = string.Empty;
}

public sealed class AdminServerStatus
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("hostname")] public string Hostname { get; set; } = string.Empty;
    [JsonPropertyName("container")] public string Container { get; set; } = string.Empty;
    [JsonPropertyName("peers")] public string Peers { get; set; } = string.Empty;
    [JsonPropertyName("awg")] public string Awg { get; set; } = string.Empty;
    [JsonPropertyName("go")] public string Go { get; set; } = string.Empty;
    [JsonPropertyName("auto_approve")] public bool AutoApprove { get; set; }
    [JsonPropertyName("auto_approve_until")] public string? AutoApproveUntil { get; set; }
    [JsonPropertyName("version")] public string Version { get; set; } = string.Empty;
    [JsonPropertyName("profile_rules")] public int ProfileRules { get; set; }
    [JsonPropertyName("public_url")] public string? PublicUrl { get; set; }
    [JsonPropertyName("tls")] public AdminTlsStatus? Tls { get; set; }
}

public sealed class AdminTlsCurrentInfo
{
    [JsonPropertyName("id")] public string Id { get; set; } = string.Empty;
    [JsonPropertyName("kind")] public string Kind { get; set; } = string.Empty;
    [JsonPropertyName("host")] public string Host { get; set; } = string.Empty;
    [JsonPropertyName("port")] public int Port { get; set; }
    [JsonPropertyName("url")] public string Url { get; set; } = string.Empty;
    [JsonPropertyName("cert_pin")] public string CertPin { get; set; } = string.Empty;
    [JsonPropertyName("active")] public bool Active { get; set; }
    [JsonPropertyName("current")] public bool Current { get; set; }
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("clients")] public int Clients { get; set; }
}

public sealed class AdminTlsGeneration
{
    [JsonPropertyName("id")] public string Id { get; set; } = string.Empty;
    [JsonPropertyName("kind")] public string Kind { get; set; } = string.Empty;
    [JsonPropertyName("host")] public string Host { get; set; } = string.Empty;
    [JsonPropertyName("port")] public int Port { get; set; }
    [JsonPropertyName("url")] public string Url { get; set; } = string.Empty;
    [JsonPropertyName("cert_pin")] public string CertPin { get; set; } = string.Empty;
    [JsonPropertyName("active")] public bool Active { get; set; }
    [JsonPropertyName("current")] public bool Current { get; set; }
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("clients")] public int Clients { get; set; }
}

public sealed class AdminTlsStatus
{
    [JsonPropertyName("managed")] public bool Managed { get; set; }
    [JsonPropertyName("current")] public AdminTlsCurrentInfo? Current { get; set; }
    [JsonPropertyName("generations")] public List<AdminTlsGeneration> Generations { get; set; } = [];
}

public sealed class AdminRequestsResponse
{
    [JsonPropertyName("requests")] public List<AdminRequestItem> Requests { get; set; } = [];
}

public sealed class AdminClientsResponse
{
    [JsonPropertyName("clients")] public List<AdminClientItem> Clients { get; set; } = [];
}

public sealed class AdminReportsResponse
{
    [JsonPropertyName("reports")] public List<AdminReportItem> Reports { get; set; } = [];
}

public sealed class ClientExport
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("client_id")] public string ClientId { get; set; } = string.Empty;
    [JsonPropertyName("request_id")] public string RequestId { get; set; } = string.Empty;
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("machine_id")] public string MachineId { get; set; } = string.Empty;
    [JsonPropertyName("public_key")] public string PublicKey { get; set; } = string.Empty;
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("created")] public string? Created { get; set; }
}

public sealed class ClientImportRequest
{
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("machine_id")] public string MachineId { get; set; } = string.Empty;
    [JsonPropertyName("public_key")] public string PublicKey { get; set; } = string.Empty;
    [JsonPropertyName("slot")] public int? Slot { get; set; }
}

public sealed class ClientImportResult
{
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("client_id")] public string ClientId { get; set; } = string.Empty;
    [JsonPropertyName("request_id")] public string RequestId { get; set; } = string.Empty;
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("profile")] public string? Profile { get; set; }
    [JsonPropertyName("device_token")] public string? DeviceToken { get; set; }
    [JsonPropertyName("control_url")] public string? ControlUrl { get; set; }
}

public sealed class ControlActionResult
{
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("client_id")] public string? ClientId { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("error")] public string? Error { get; set; }
}

public sealed class ServerStatus
{
    public string Host { get; set; } = string.Empty;
    public bool Reachable { get; set; }
    public string Hostname { get; set; } = string.Empty;
    public string Container { get; set; } = string.Empty;
    public string Peers { get; set; } = string.Empty;
    public string Awg { get; set; } = string.Empty;
    public string Go { get; set; } = string.Empty;
    public string Error { get; set; } = string.Empty;
}

public sealed class AdminControlException : Exception
{
    public int? ExitCode { get; }
    public string? StandardError { get; }

    public AdminControlException(string message, int? exitCode = null, string? standardError = null, Exception? inner = null)
        : base(message, inner)
    {
        ExitCode = exitCode;
        StandardError = standardError;
    }
}
