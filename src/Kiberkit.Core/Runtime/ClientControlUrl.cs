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
    [JsonPropertyName("cert_pin")] public string? CertPin { get; set; }
    [JsonPropertyName("slot")] public int? Slot { get; set; }
    [JsonPropertyName("ip")] public string? Ip { get; set; }
    [JsonPropertyName("profile")] public string? Profile { get; set; }
    [JsonPropertyName("device_token")] public string? DeviceToken { get; set; }
}

/// <summary>Per-client control plane connection (URL + optional self-signed certificate pin).</summary>
public sealed record ServerConnection(Uri BaseUri, string Pin, string Name = "");

/// <summary>Per-client control plane URL and TLS pin saved by an enrollment/transfer/import.</summary>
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

    public static string? ReadPin(string root, string? profile)
    {
        if (string.IsNullOrWhiteSpace(root) || string.IsNullOrWhiteSpace(profile)) return null;
        try
        {
            var path = Path.Combine(root, "configs", ProfileInstaller.SanitizeName(profile), CertPin.FileName);
            if (!File.Exists(path)) return null;
            return CertPin.Normalize(File.ReadAllText(path, Encoding.UTF8));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>Writes control-url.txt and cert-pin.txt for an existing profile (used by TLS checkin switch).</summary>
    public static void WriteConnection(string root, string profile, string serverUrl, string? pin)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        if (string.IsNullOrWhiteSpace(profile)) throw new ArgumentException("profile is required", nameof(profile));
        var normalized = Normalize(serverUrl) ?? throw new ArgumentException("server url must be https or loopback http", nameof(serverUrl));
        var normalizedPin = string.IsNullOrWhiteSpace(pin) ? null : CertPin.Normalize(pin)
            ?? throw new ArgumentException("cert pin must be a 64-character SHA-256 hex string", nameof(pin));
        var dir = Path.Combine(root, "configs", ProfileInstaller.SanitizeName(profile));
        Directory.CreateDirectory(dir);
        File.WriteAllText(Path.Combine(dir, FileName), normalized, new UTF8Encoding(false));
        var pinPath = Path.Combine(dir, CertPin.FileName);
        if (normalizedPin is not null) File.WriteAllText(pinPath, normalizedPin, new UTF8Encoding(false));
        else if (File.Exists(pinPath)) File.Delete(pinPath);
    }

    /// <summary>Marks the profile as using the given pin (empty pin removes cert-pin.txt).</summary>
    public static void WritePin(string root, string profile, string? pin)
    {
        if (string.IsNullOrWhiteSpace(root) || string.IsNullOrWhiteSpace(profile)) return;
        var normalizedPin = string.IsNullOrWhiteSpace(pin) ? null : CertPin.Normalize(pin)
            ?? throw new ArgumentException("cert pin must be a 64-character SHA-256 hex string", nameof(pin));
        var dir = Path.Combine(root, "configs", ProfileInstaller.SanitizeName(profile));
        Directory.CreateDirectory(dir);
        var pinPath = Path.Combine(dir, CertPin.FileName);
        if (normalizedPin is not null) File.WriteAllText(pinPath, normalizedPin, new UTF8Encoding(false));
        else if (File.Exists(pinPath)) File.Delete(pinPath);
    }

    /// <summary>Environment override (KK_ENROLL_SERVER) wins; otherwise saved transfer URL; otherwise global join server.</summary>
    public static string? ResolveBase(string? envOverride, string root, string? profile)
    {
        var env = ParseEnvUrl(envOverride);
        if (env is not null) return env.AbsoluteUri;
        var saved = Read(root, profile);
        if (saved is not null) return saved.AbsoluteUri;
        return new ClientServerSettingsStore(root).Load()?.ServerUrl;
    }

    public static string ResolvePin(string? envOverride, string root, string? profile)
    {
        var envPin = CertPin.Normalize(Environment.GetEnvironmentVariable("KK_ENROLL_PIN"));
        var env = ParseEnvUrl(envOverride);
        if (env is not null)
        {
            if (envPin is not null) return envPin;
            var selected = Parse(envOverride);
            var saved = Read(root, profile);
            if (saved is not null && SameServer(saved, selected)) return ReadPin(root, profile) ?? string.Empty;
            var global = new ClientServerSettingsStore(root).Load();
            if (global is not null && Parse(global.ServerUrl) is { } globalUri && SameServer(globalUri, selected))
                return global.CertPin;
            return string.Empty;
        }
        var profileUrl = Read(root, profile);
        if (profileUrl is not null)
        {
            var profilePin = ReadPin(root, profile);
            if (!string.IsNullOrEmpty(profilePin)) return profilePin;
            var globalOpt = new ClientServerSettingsStore(root).Load();
            if (globalOpt is not null && Parse(globalOpt.ServerUrl) is { } g && SameServer(g, profileUrl))
                return globalOpt.CertPin;
            return string.Empty;
        }
        return new ClientServerSettingsStore(root).Load()?.CertPin ?? string.Empty;
    }

    public static ServerConnection Resolve(string? envOverride, string root, string? profile)
    {
        var baseText = ResolveBase(envOverride, root, profile) ?? DefaultBaseUrl;
        var baseUri = Parse(baseText) ?? new Uri(DefaultBaseUrl);
        var pin = ResolvePin(envOverride, root, profile);
        var global = new ClientServerSettingsStore(root).Load();
        var name = global is not null && Parse(global.ServerUrl) is { } g && SameServer(g, baseUri) ? global.Name : string.Empty;
        return new ServerConnection(baseUri, pin, name);
    }

    private static Uri? ParseEnvUrl(string? envOverride)
    {
        if (string.IsNullOrWhiteSpace(envOverride)) return null;
        if (!Uri.TryCreate(envOverride.Trim(), UriKind.Absolute, out var envUri)) return null;
        if (envUri.Scheme == Uri.UriSchemeHttps) return envUri;
        if (envUri.Scheme == Uri.UriSchemeHttp && envUri.IsLoopback) return envUri;
        return null;
    }

    private static bool SameServer(Uri a, Uri b) =>
        string.Equals(a.AbsoluteUri.TrimEnd('/'), b.AbsoluteUri.TrimEnd('/'), StringComparison.OrdinalIgnoreCase);
}
