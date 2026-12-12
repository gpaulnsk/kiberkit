using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Profiles;

/// <summary>Metadata of a profile v2 (shared/profile-v2.schema.json).</summary>
public sealed class ProfileMetadata
{
    [JsonPropertyName("schema")] public int Schema { get; set; }
    [JsonPropertyName("requires_local_key")] public bool RequiresLocalKey { get; set; }
    [JsonPropertyName("private_key_placeholder")] public string PrivateKeyPlaceholder { get; set; } = ProfileV2.LocalKeyPlaceholder;
    [JsonPropertyName("server_id")] public string? ServerId { get; set; }
    [JsonPropertyName("profile_version")] public string? ProfileVersion { get; set; }
    [JsonPropertyName("public_key")] public string? PublicKey { get; set; }
}

/// <summary>
/// Text-level operations on a mihomo profile v2. The server never sends the
/// private key: it ships the text with <see cref="LocalKeyPlaceholder"/> and the
/// client substitutes the local key before starting the core.
/// </summary>
public static partial class ProfileV2
{
    public const string LocalKeyPlaceholder = "__KK_LOCAL_KEY__";
    public const int SchemaVersion = 2;

    [GeneratedRegex("__KK_[A-Z0-9_]+")]
    private static partial Regex PlaceholderRegex();

    /// <summary>Returns distinct unresolved __KK_* placeholders in order of appearance.</summary>
    public static IReadOnlyList<string> FindPlaceholders(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        return PlaceholderRegex().Matches(text)
            .Select(match => match.Value)
            .Distinct(StringComparer.Ordinal)
            .ToArray();
    }

    public static bool HasUnresolvedPlaceholders(string text) => FindPlaceholders(text).Count > 0;

    /// <summary>Replaces every __KK_LOCAL_KEY__ with the local WireGuard private key.</summary>
    public static string ReplaceLocalKey(string text, string privateKey)
    {
        ArgumentNullException.ThrowIfNull(text);
        if (string.IsNullOrWhiteSpace(privateKey)) throw new ArgumentException("private key is required", nameof(privateKey));
        if (privateKey.Any(char.IsWhiteSpace)) throw new ArgumentException("private key must be a single base64 token", nameof(privateKey));
        if (!text.Contains(LocalKeyPlaceholder, StringComparison.Ordinal))
            throw new InvalidOperationException("profile has no " + LocalKeyPlaceholder + " placeholder");

        return text.Replace(LocalKeyPlaceholder, privateKey, StringComparison.Ordinal);
    }

    /// <summary>Parses and validates profile v2 metadata (separate JSON document).</summary>
    public static ProfileMetadata ParseMetadata(string json)
    {
        ArgumentNullException.ThrowIfNull(json);

        ProfileMetadata metadata;
        try
        {
            metadata = JsonSerializer.Deserialize<ProfileMetadata>(json, KkJson.Options)
                ?? throw new FormatException("empty profile metadata");
        }
        catch (JsonException ex)
        {
            throw new FormatException("invalid profile metadata json", ex);
        }

        if (metadata.Schema != SchemaVersion) throw new FormatException($"unsupported profile schema {metadata.Schema}");
        if (!metadata.RequiresLocalKey) throw new FormatException("profile metadata must require a local key");
        if (!string.Equals(metadata.PrivateKeyPlaceholder, LocalKeyPlaceholder, StringComparison.Ordinal))
            throw new FormatException($"unexpected private key placeholder '{metadata.PrivateKeyPlaceholder}'");

        return metadata;
    }
}
