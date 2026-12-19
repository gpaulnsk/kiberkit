using System.Text;

namespace Kiberkit.Android.Maui;

/// <summary>
/// Packages that use the VPN. Apps not listed bypass the tunnel (direct).
/// An empty list means "all apps" (fallback).
/// </summary>
public static class VpnAllowlist
{
    public static readonly string[] Defaults = ServiceCatalog.DefaultPackages;

    private static string FilePath =>
        Path.Combine(Platform.AppContext.FilesDir!.AbsolutePath, "vpn", "included.txt");

    private static string MigrationMarkerPath =>
        Path.Combine(Platform.AppContext.FilesDir!.AbsolutePath, "vpn", "google-play-defaults.v1");

    private static void MarkGooglePlayDefaultsMigrated()
    {
        try
        {
            var directory = Path.GetDirectoryName(MigrationMarkerPath);
            if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
            File.WriteAllText(MigrationMarkerPath, "1", new UTF8Encoding(false));
        }
        catch (Exception)
        {
        }
    }

    public static HashSet<string> Load()
    {
        try
        {
            if (!File.Exists(FilePath))
            {
                MarkGooglePlayDefaultsMigrated();
                return new HashSet<string>(Defaults, StringComparer.Ordinal);
            }
            var set = File.ReadAllLines(FilePath, Encoding.UTF8)
                .Select(line => line.Trim())
                .Where(line => line.Length > 0)
                .ToHashSet(StringComparer.Ordinal);
            if (!File.Exists(MigrationMarkerPath))
            {
                // Existing installs created before Google Play defaults were added:
                // enable Play Store/Services once so apps can update via the VPN.
                foreach (var package in ServiceCatalog.GooglePlayDefaults) set.Add(package);
                Save(set);
                MarkGooglePlayDefaultsMigrated();
            }
            return set;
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
                var launchable = manager.GetLaunchIntentForPackage(package) is not null;
                var alwaysListed = Array.IndexOf(AndroidClientPlatform.AlwaysListed, package) >= 0;
                if (!launchable && !alwaysListed) continue;
                // Google Play Services/Framework have no launcher, but still must
                // exist as installed packages before AddAllowedApplication.
                manager.GetApplicationInfo(package, global::Android.Content.PM.PackageInfoFlags.MetaData);
                result.Add(package);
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
