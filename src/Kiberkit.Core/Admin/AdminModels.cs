using System.Text.Json;
using System.Text.Json.Serialization;
using Kiberkit.Core.Enrollment;

namespace Kiberkit.Core.Admin;

/// <summary>admin/settings.json — same keys as the PowerShell admin.</summary>
public sealed class AdminSettings
{
    public const string DefaultVpsHost = "46.226.165.226";
    public const string DefaultSshUser = "root";

    public string VpsHost { get; set; } = DefaultVpsHost;
    public string SshUser { get; set; } = DefaultSshUser;
    public string MiniDir { get; set; } = string.Empty;
    public string Registry { get; set; } = string.Empty;
    public string ReportsDir { get; set; } = string.Empty;
    public string PendingFile { get; set; } = string.Empty;
    public string RepoPath { get; set; } = string.Empty;
    public int ProxyPort { get; set; } = 7890;

    public static AdminSettings Normalize(AdminSettings? settings)
    {
        settings ??= new AdminSettings();
        settings.VpsHost = string.IsNullOrWhiteSpace(settings.VpsHost) ? DefaultVpsHost : settings.VpsHost.Trim();
        settings.SshUser = string.IsNullOrWhiteSpace(settings.SshUser) ? DefaultSshUser : settings.SshUser.Trim();
        settings.MiniDir = settings.MiniDir?.Trim() ?? string.Empty;
        settings.Registry = settings.Registry?.Trim() ?? string.Empty;
        settings.ReportsDir = settings.ReportsDir?.Trim() ?? string.Empty;
        settings.PendingFile = settings.PendingFile?.Trim() ?? string.Empty;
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
}

public sealed class AdminReportItem
{
    [JsonPropertyName("id")] public long Id { get; set; }
    [JsonPropertyName("request_id")] public string? RequestId { get; set; }
    [JsonPropertyName("client_id")] public string? ClientId { get; set; }
    [JsonPropertyName("created")] public string? Created { get; set; }
    [JsonPropertyName("payload")] public JsonElement? Payload { get; set; }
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
