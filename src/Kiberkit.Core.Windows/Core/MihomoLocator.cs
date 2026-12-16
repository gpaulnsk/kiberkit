namespace Kiberkit.Core.Windows.Core;

/// <summary>Locates the mihomo binary next to the app or in the Kiberkit root.</summary>
public static class MihomoLocator
{
    private static readonly string[] Names = ["mihomo.exe", "mihomo-windows-amd64-compatible.exe"];

    public static string? Find(string root, string? appDirectory = null)
    {
        if (appDirectory is not null)
        {
            var local = FindIn(Path.Combine(appDirectory, "core"));
            if (local is not null) return local;
        }

        return FindIn(Path.Combine(root, "core"));
    }

    private static string? FindIn(string directory)
    {
        foreach (var name in Names)
        {
            var path = Path.Combine(directory, name);
            if (File.Exists(path)) return path;
        }

        return null;
    }
}
