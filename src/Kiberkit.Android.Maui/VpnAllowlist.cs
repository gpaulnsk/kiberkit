using System.Text;

namespace Kiberkit.Android.Maui;

/// <summary>
/// Packages that use the VPN. Apps not listed bypass the tunnel (direct).
/// An empty list means "all apps" (fallback).
/// </summary>
public static class VpnAllowlist
{
    public static readonly string[] Defaults =
    [
        "com.openai.chatgpt",
        "com.google.android.apps.bard",
        "com.google.android.googlequicksearchbox",
        "com.google.android.youtube",
        "org.telegram.messenger",
        "com.android.chrome",
        "org.mozilla.firefox",
    ];

    private static string FilePath =>
        Path.Combine(Platform.AppContext.FilesDir!.AbsolutePath, "vpn", "included.txt");

    public static HashSet<string> Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return new HashSet<string>(Defaults, StringComparer.Ordinal);
            return File.ReadAllLines(FilePath, Encoding.UTF8)
                .Select(line => line.Trim())
                .Where(line => line.Length > 0)
                .ToHashSet(StringComparer.Ordinal);
        }
        catch (Exception)
        {
            return new HashSet<string>(Defaults, StringComparer.Ordinal);
        }
    }

    public static void Set(string package, bool included)
    {
        var set = Load();
        if (included) set.Add(package);
        else set.Remove(package);
        Save(set);
    }

    /// <summary>
    /// Only packages that are installed and launchable take part in the tunnel.
    /// Defaults for apps that are not installed must not keep the list "non-empty".
    /// </summary>
    public static HashSet<string> Effective(HashSet<string> set)
    {
        var manager = Platform.AppContext.PackageManager!;
        var result = new HashSet<string>(StringComparer.Ordinal);
        foreach (var package in set)
        {
            try
            {
                if (manager.GetLaunchIntentForPackage(package) is not null) result.Add(package);
            }
            catch (Exception)
            {
            }
        }
        return result;
    }

    public static HashSet<string> LoadEffective() => Effective(Load());

    private static void Save(HashSet<string> set)
    {
        try
        {
            var directory = Path.GetDirectoryName(FilePath);
            if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
            File.WriteAllLines(FilePath, set.OrderBy(value => value, StringComparer.Ordinal), Encoding.UTF8);
        }
        catch (Exception)
        {
        }
    }
}
