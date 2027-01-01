using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Enrollment;

/// <summary>Body of POST /api/v2/request. Field names are fixed by the server (snake_case).</summary>
public sealed class EnrollmentRequest
{
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("machine_id")] public string MachineId { get; set; } = string.Empty;
    [JsonPropertyName("public_key")] public string PublicKey { get; set; } = string.Empty;
    [JsonPropertyName("os")] public string? Os { get; set; }
    [JsonPropertyName("client_version")] public string? ClientVersion { get; set; }
}

/// <summary>201 response of POST /api/v2/request.</summary>
public sealed class EnrollmentResponse
{
    [JsonPropertyName("request_id")] public string RequestId { get; set; } = string.Empty;
    [JsonPropertyName("pending_token")] public string PendingToken { get; set; } = string.Empty;
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("expires_at")] public string? ExpiresAt { get; set; }
}

/// <summary>200 response of GET /api/v2/request/{id}.</summary>
public sealed class EnrollmentStatus
{
    [JsonPropertyName("status")] public string Status { get; set; } = string.Empty;
    [JsonPropertyName("profile_id")] public string? ProfileId { get; set; }
    [JsonPropertyName("device_token")] public string? DeviceToken { get; set; }
    [JsonPropertyName("profile")] public string? Profile { get; set; }
    [JsonPropertyName("control_url")] public string? ControlUrl { get; set; }
    [JsonPropertyName("cert_pin")] public string? CertPin { get; set; }
    [JsonPropertyName("tls_generation")] public string? TlsGeneration { get; set; }

    [JsonIgnore]
    public bool IsApproved =>
        string.Equals(Status, "approved", StringComparison.OrdinalIgnoreCase) &&
        !string.IsNullOrWhiteSpace(Profile);
}

/// <summary>Current TLS generation advertised by the control plane.</summary>
public sealed class TlsCurrentInfo
{
    [JsonPropertyName("id")] public string Id { get; set; } = string.Empty;
    [JsonPropertyName("url")] public string Url { get; set; } = string.Empty;
    [JsonPropertyName("cert_pin")] public string CertPin { get; set; } = string.Empty;
}

public sealed class CheckinTls
{
    [JsonPropertyName("current")] public TlsCurrentInfo? Current { get; set; }
}

/// <summary>200 response of GET /api/v2/info.</summary>
public sealed class ServerInfoResponse
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("product")] public string Product { get; set; } = string.Empty;
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("version")] public string Version { get; set; } = string.Empty;
    [JsonPropertyName("public_url")] public string PublicUrl { get; set; } = string.Empty;
    [JsonPropertyName("tls")] public CheckinTls? Tls { get; set; }
}

/// <summary>200 response of POST /api/v2/client/checkin.</summary>
public sealed class CheckinResponse
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("tls")] public CheckinTls? Tls { get; set; }
}

/// <summary>Body of POST /api/v2/client/profile.</summary>
public sealed class ClientProfileRequest
{
    [JsonPropertyName("profile_sha256")] public string ProfileSha256 { get; set; } = string.Empty;
}

/// <summary>200 response of POST /api/v2/client/profile.</summary>
public sealed class ClientProfileResponse
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("profile_sha256")] public string ProfileSha256 { get; set; } = string.Empty;
    [JsonPropertyName("changed")] public bool Changed { get; set; }
    [JsonPropertyName("profile")] public string? Profile { get; set; }
}

/// <summary>Local enrollment state (data/enrollment.json).</summary>
public sealed class EnrollmentState
{
    public string RequestId { get; set; } = string.Empty;
    public string PendingToken { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Status { get; set; } = "pending";
    public string? Created { get; set; }
}

/// <summary>Body of POST /api/v2/state (device token auth).</summary>
public sealed class ClientState
{
    [JsonPropertyName("machine_id")] public string MachineId { get; set; } = string.Empty;
    [JsonPropertyName("client_version")] public string? ClientVersion { get; set; }
    [JsonPropertyName("profile_id")] public string? ProfileId { get; set; }
}

/// <summary>One HTTP probe result inside a diagnostic report.</summary>
public sealed class ProbeResult
{
    [JsonPropertyName("http")] public int Http { get; set; }
    [JsonPropertyName("time")] public double Time { get; set; }
    [JsonPropertyName("error")] public string? Error { get; set; }
}

/// <summary>Body of POST /api/v2/report (device token auth).</summary>
public sealed class DiagnosticReport
{
    [JsonPropertyName("request_id")] public string? RequestId { get; set; }
    [JsonPropertyName("url")] public string? Url { get; set; }
    [JsonPropertyName("proxy")] public ProbeResult? Proxy { get; set; }
    [JsonPropertyName("direct")] public ProbeResult? Direct { get; set; }
    [JsonPropertyName("dns_ms")] public int? DnsMs { get; set; }
    [JsonPropertyName("route")] public string? Route { get; set; }
    [JsonPropertyName("exit_ip")] public string? ExitIp { get; set; }
    [JsonPropertyName("client_version")] public string? ClientVersion { get; set; }
}

/// <summary>200 response of POST /api/v2/report for a reported link.</summary>
public sealed class ReportResponse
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

public sealed class EnrollmentException : Exception
{
    public HttpStatusCode? StatusCode { get; }
    public string? ServerError { get; }

    public EnrollmentException(string message, HttpStatusCode? statusCode = null, string? serverError = null, Exception? inner = null)
        : base(message, inner)
    {
        StatusCode = statusCode;
        ServerError = serverError;
    }
}

/// <summary>
/// Stores pending enrollment state as UTF-8 without BOM. The file contains the
/// pending token, so callers must restrict access to the current user.
/// </summary>
public sealed class EnrollmentStateStore
{
    public string FilePath { get; }

    public EnrollmentStateStore(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) throw new ArgumentException("file path is required", nameof(filePath));
        FilePath = filePath;
    }

    public EnrollmentState? Load()
    {
        if (!File.Exists(FilePath)) return null;
        try
        {
            return JsonSerializer.Deserialize<EnrollmentState>(File.ReadAllText(FilePath, Encoding.UTF8), KkJson.Options);
        }
        catch (JsonException)
        {
            return null;
        }
        catch (IOException)
        {
            return null;
        }
    }

    public void Save(EnrollmentState state)
    {
        ArgumentNullException.ThrowIfNull(state);
        var directory = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        var json = JsonSerializer.Serialize(state, KkJson.Options);
        var temp = FilePath + ".tmp";
        File.WriteAllText(temp, json, new UTF8Encoding(false));
        File.Move(temp, FilePath, overwrite: true);
    }

    public void Clear()
    {
        if (File.Exists(FilePath)) File.Delete(FilePath);
    }
}
