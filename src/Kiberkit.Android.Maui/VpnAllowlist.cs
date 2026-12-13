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
