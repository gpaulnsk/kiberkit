namespace Kiberkit.Core.Admin;

/// <summary>Deterministic subtle colors used to distinguish servers in admin lists.</summary>
public static class ServerColorPalette
{
    private static readonly string[] Colors =
    [
        "#7FA8E8",
        "#7CC79B",
        "#E5C06B",
        "#E08BB8",
        "#B79CE8",
        "#6FC5D8",
        "#E39A6B",
        "#9EB8E8",
    ];

    public static string For(string? serverId, string? serverName = null)
    {
        var key = !string.IsNullOrWhiteSpace(serverId) ? serverId.Trim() : (serverName ?? string.Empty).Trim();
        if (key.Length == 0) key = "server";
        uint hash = 2166136261;
        foreach (var c in key.ToUpperInvariant())
        {
            hash ^= c;
            hash *= 16777619;
        }
        return Colors[hash % Colors.Length];
    }
}
