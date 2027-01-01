namespace Kiberkit.Core.Admin;

/// <summary>Deterministic subtle colors used to distinguish servers in admin lists.</summary>
public static class ServerColorPalette
{
    // Cool non-signal hues only (no red/orange/yellow/green): names stay distinguishable
    // without looking like status indicators.
    private static readonly string[] Colors =
    [
        "#7FA8E8",
        "#6EC6D9",
        "#8FA0F2",
        "#9E9CF0",
        "#B49CEB",
        "#C79AE0",
        "#D89BD0",
        "#A3B8D8",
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
