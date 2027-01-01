using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Runtime;

/// <summary>Stores and validates the SHA-256 pin of a server's self-signed TLS certificate.</summary>
public static class CertPin
{
    public const string FileName = "cert-pin.txt";

    public static string? Normalize(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var pin = value.Trim().Replace(":", string.Empty).Replace(" ", string.Empty).ToLowerInvariant();
        return IsValid(pin) ? pin : null;
    }

    public static bool IsValid(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return false;
        var pin = value.Trim();
        return pin.Length == 64 && pin.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f' or >= 'A' and <= 'F');
    }

    public static string? FromCertificate(byte[] rawCertificate)
    {
        if (rawCertificate is null || rawCertificate.Length == 0) return null;
        return Convert.ToHexString(SHA256.HashData(rawCertificate)).ToLowerInvariant();
    }
}

/// <summary>Global server advertised by a join QR/link before the first profile is installed (data/server.json).</summary>
public sealed class ClientServerSettings
{
    [JsonPropertyName("server_url")] public string ServerUrl { get; set; } = string.Empty;
    [JsonPropertyName("cert_pin")] public string CertPin { get; set; } = string.Empty;
    [JsonPropertyName("name")] public string Name { get; set; } = string.Empty;
}

public sealed class ClientServerSettingsStore
{
    public string FilePath { get; }

    public ClientServerSettingsStore(string root)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        FilePath = Path.Combine(root, "data", "server.json");
    }

    public ClientServerSettings? Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return null;
            var doc = JsonSerializer.Deserialize<ClientServerSettings>(File.ReadAllText(FilePath, Encoding.UTF8), KkJson.Options);
            if (doc is null || ClientControlUrl.Parse(doc.ServerUrl) is null) return null;
            doc.ServerUrl = ClientControlUrl.Parse(doc.ServerUrl)!.AbsoluteUri.TrimEnd('/');
            doc.CertPin = CertPin.Normalize(doc.CertPin) ?? string.Empty;
            return doc;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return null;
        }
    }

    public void Save(string serverUrl, string? pin, string? name = null)
    {
        var uri = ClientControlUrl.Parse(serverUrl) ?? throw new ArgumentException("server url must be https or loopback http", nameof(serverUrl));
        var normalizedPin = string.IsNullOrWhiteSpace(pin) ? string.Empty : CertPin.Normalize(pin) ?? throw new ArgumentException("cert pin must be a 64-character SHA-256 hex string", nameof(pin));
        var doc = new ClientServerSettings
        {
            ServerUrl = uri.AbsoluteUri.TrimEnd('/'),
            CertPin = normalizedPin,
            Name = (name ?? string.Empty).Trim(),
        };
        var dir = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        var tmp = FilePath + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(doc, KkJson.Options), new UTF8Encoding(false));
        File.Move(tmp, FilePath, overwrite: true);
    }
}

public sealed record ServerJoinLinkData(Uri Server, string Pin, string Name);

/// <summary>Builds and parses kiberkit://enroll?server=...&amp;pin=...&amp;name=... links.</summary>
public static class ServerJoinLink
{
    public const string Scheme = "kiberkit";
    public const string EnrollHost = "enroll";

    public static string Build(Uri server, string? pin, string? name = null)
    {
        ArgumentNullException.ThrowIfNull(server);
        var normalizedServer = ClientControlUrl.Parse(server.AbsoluteUri)
            ?? throw new ArgumentException("server url must be https or loopback http", nameof(server));
        var normalizedPin = string.IsNullOrWhiteSpace(pin) ? string.Empty : CertPin.Normalize(pin) ?? string.Empty;
        var builder = new StringBuilder("kiberkit://enroll?server=");
        builder.Append(Uri.EscapeDataString(normalizedServer.AbsoluteUri.TrimEnd('/')));
        if (normalizedPin.Length > 0)
        {
            builder.Append("&pin=").Append(Uri.EscapeDataString(normalizedPin));
        }
        if (!string.IsNullOrWhiteSpace(name))
        {
            builder.Append("&name=").Append(Uri.EscapeDataString(name.Trim()));
        }
        return builder.ToString();
    }

    public const string DefaultShareBase = "https://kiberkit.duckdns.org";

    public static string BuildJoinPageUrl(Uri server)
    {
        ArgumentNullException.ThrowIfNull(server);
        var normalized = ClientControlUrl.Parse(server.AbsoluteUri)
            ?? throw new ArgumentException("server url must be https or loopback http", nameof(server));
        return normalized.AbsoluteUri.TrimEnd('/') + "/join";
    }

    /// <summary>
    /// Clean HTTPS link for messengers: https://kiberkit.duckdns.org/join/&lt;base64url(server|pin|name)&gt;.
    /// The landing page downloads the client for the user's OS and offers kiberkit://enroll.
    /// </summary>
    public static string BuildShareLink(Uri server, string? pin, string? name = null, string? shareBase = null)
    {
        ArgumentNullException.ThrowIfNull(server);
        var normalized = ClientControlUrl.Parse(server.AbsoluteUri)
            ?? throw new ArgumentException("server url must be https or loopback http", nameof(server));
        var normalizedPin = string.IsNullOrWhiteSpace(pin) ? string.Empty
            : CertPin.Normalize(pin) ?? throw new ArgumentException("cert pin must be a 64-character SHA-256 hex string", nameof(pin));
        var payload = normalized.AbsoluteUri.TrimEnd('/') + "|" + normalizedPin + "|" + (name ?? string.Empty).Trim();
        var token = Convert.ToBase64String(Encoding.UTF8.GetBytes(payload)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var root = string.IsNullOrWhiteSpace(shareBase) ? DefaultShareBase : shareBase!.Trim().TrimEnd('/');
        return root + "/join/" + token;
    }

    public static ServerJoinLinkData? Parse(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        if (!Uri.TryCreate(value.Trim(), UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme is "http" or "https")
            return ParseShareLink(uri);
        if (!string.Equals(uri.Scheme, Scheme, StringComparison.OrdinalIgnoreCase)) return null;
        if (!string.Equals(uri.Host, EnrollHost, StringComparison.OrdinalIgnoreCase)) return null;
        var query = ParseQuery(uri.Query);
        query.TryGetValue("server", out var serverValue);
        var server = ClientControlUrl.Parse(serverValue);
        if (server is null) return null;
        query.TryGetValue("pin", out var pinValue);
        var pin = string.Empty;
        if (!string.IsNullOrWhiteSpace(pinValue))
        {
            pin = CertPin.Normalize(pinValue) ?? string.Empty;
            if (pin.Length == 0) return null;
        }
        query.TryGetValue("name", out var nameValue);
        var name = (nameValue ?? string.Empty).Trim();
        if (name.Length > 40) name = name[..40];
        return new ServerJoinLinkData(server, pin, name);
    }

    private static ServerJoinLinkData? ParseShareLink(Uri uri)
    {
        var match = Regex.Match(uri.AbsolutePath, "^/join/([A-Za-z0-9_-]{1,1024})/?$");
        if (!match.Success) return null;
        var token = match.Groups[1].Value;
        if (string.Equals(token, "windows", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(token, "android", StringComparison.OrdinalIgnoreCase))
            return null;
        try
        {
            var b64 = token.Replace('-', '+').Replace('_', '/');
            b64 = b64.PadRight(b64.Length + (4 - b64.Length % 4) % 4, '=');
            var raw = Encoding.UTF8.GetString(Convert.FromBase64String(b64));
            var parts = raw.Split('|', 3);
            var server = ClientControlUrl.Parse(parts[0].Trim());
            if (server is null) return null;
            var pin = string.Empty;
            if (parts.Length > 1 && !string.IsNullOrWhiteSpace(parts[1]))
            {
                pin = CertPin.Normalize(parts[1]) ?? string.Empty;
                if (pin.Length == 0) return null;
            }
            var name = parts.Length > 2 ? parts[2].Trim() : string.Empty;
            if (name.Length > 40) name = name[..40];
            return new ServerJoinLinkData(server, pin, name);
        }
        catch (FormatException)
        {
            return null;
        }
        catch (DecoderFallbackException)
        {
            return null;
        }
    }

    private static Dictionary<string, string> ParseQuery(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var text = query.TrimStart('?');
        if (text.Length == 0) return result;
        foreach (var part in text.Split('&'))
        {
            if (part.Length == 0) continue;
            var eq = part.IndexOf('=');
            var key = eq < 0 ? part : part[..eq];
            var val = eq < 0 ? string.Empty : part[(eq + 1)..];
            try
            {
                key = Uri.UnescapeDataString(key.Replace('+', ' '));
                val = Uri.UnescapeDataString(val.Replace('+', ' '));
            }
            catch (UriFormatException)
            {
                continue;
            }
            result[key] = val;
        }
        return result;
    }
}

public static class ServerJoinLinkApplier
{
    /// <summary>Saves the server advertised by a kiberkit://enroll link so the next enrollment uses it.</summary>
    public static ServerJoinLinkData Apply(string root, string link)
    {
        var parsed = ServerJoinLink.Parse(link) ?? throw new InvalidOperationException("invalid kiberkit://enroll link");
        new ClientServerSettingsStore(root).Save(parsed.Server.AbsoluteUri, parsed.Pin, parsed.Name);
        return parsed;
    }
}
