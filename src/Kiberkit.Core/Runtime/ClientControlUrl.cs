using System.Text;
using System.Text.Json.Serialization;
using Kiberkit.Core.Profiles;

namespace Kiberkit.Core.Runtime;

/// <summary>Subset of the admin transfer package (transfers/*.json) used by clients.</summary>
public sealed class ClientTransferPackage
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
    [JsonPropertyName("machine_id")] public string MachineId { get; set; } = string.Empty;
    [JsonPropertyName("public_key")] public string PublicKey { get; set; } = string.Empty;
    [JsonPropertyName("target_server")] public string? TargetServer { get; set; }
    [JsonPropertyName("control_url")] public string? ControlUrl { get; set; }
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("profile")] public string? Profile { get; set; }
    [JsonPropertyName("device_token")] public string? DeviceToken { get; set; }
}

/// <summary>Per-client control plane URL saved by a client transfer import.</summary>
public static class ClientControlUrl
{
    public const string DefaultBaseUrl = "https://kiberkit.duckdns.org/";
    public const string FileName = "control-url.txt";

    /// <summary>Accepts https URLs and http loopback (tests/dev) only.</summary>
    public static Uri? Parse(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        if (!Uri.TryCreate(value.Trim(), UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme == Uri.UriSchemeHttps) return uri;
        if (uri.Scheme == Uri.UriSchemeHttp && uri.IsLoopback) return uri;
        return null;
    }

    public static string? Normalize(string? value) => Parse(value)?.AbsoluteUri;

    public static Uri? Read(string root, string? profile)
    {
        if (string.IsNullOrWhiteSpace(root) || string.IsNullOrWhiteSpace(profile)) return null;
        try
        {
            var path = Path.Combine(root, "configs", ProfileInstaller.SanitizeName(profile), FileName);
            if (!File.Exists(path)) return null;
            return Parse(File.ReadAllText(path, Encoding.UTF8));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>Environment override (KK_ENROLL_SERVER) wins; otherwise the saved transfer URL.</summary>
    public static string? ResolveBase(string? envOverride, string root, string? profile)
    {
        if (!string.IsNullOrWhiteSpace(envOverride) &&
            Uri.TryCreate(envOverride.Trim(), UriKind.Absolute, out var envUri) &&
            (envUri.Scheme == Uri.UriSchemeHttp || envUri.Scheme == Uri.UriSchemeHttps))
        {
            return envUri.AbsoluteUri;
        }
        return Read(root, profile)?.AbsoluteUri;
    }
}
