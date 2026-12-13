using System.Text;

namespace Kiberkit.Android.Maui;

/// <summary>Packages that bypass the VPN (split tunneling).</summary>
public static class VpnExclusions
{
    private static string FilePath =>
        Path.Combine(Platform.AppContext.FilesDir!.AbsolutePath, "vpn", "excluded.txt");

    public static HashSet<string> Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return new HashSet<string>(StringComparer.Ordinal);
            return File.ReadAllLines(FilePath, Encoding.UTF8)
                .Select(line => line.Trim())
                .Where(line => line.Length > 0)
                .ToHashSet(StringComparer.Ordinal);
        }
        catch (Exception)
        {
            return new HashSet<string>(StringComparer.Ordinal);
        }
    }

    public static void Set(string package, bool excluded)
    {
        var set = Load();
        if (excluded) set.Add(package);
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
