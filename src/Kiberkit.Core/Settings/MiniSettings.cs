using System.Text;
using System.Text.Json;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Settings;

/// <summary>Client settings stored in settings.json (same keys as the PowerShell Mini).</summary>
public sealed class MiniSettings
{
    public const string DefaultProfile = "client1";

    public static readonly string[] Modes = ["rule", "global", "direct"];

    public string Profile { get; set; } = DefaultProfile;
    public bool SystemProxy { get; set; } = true;
    public bool AutoStartCore { get; set; } = true;
    public int ProxyPort { get; set; } = 7890;
    public int DnsPort { get; set; } = 1053;
    public int ApiPort { get; set; } = 9090;
    public string Mode { get; set; } = "rule";

    /// <summary>Clamps values to the ranges the PowerShell client accepts.</summary>
    public static MiniSettings Normalize(MiniSettings? settings)
    {
        settings ??= new MiniSettings();
        settings.Profile = string.IsNullOrWhiteSpace(settings.Profile) ? DefaultProfile : settings.Profile.Trim();
        settings.Mode = Modes.Contains(settings.Mode, StringComparer.OrdinalIgnoreCase)
            ? settings.Mode.ToLowerInvariant()
            : "rule";
        settings.ProxyPort = NormalizePort(settings.ProxyPort, 7890);
        settings.DnsPort = NormalizePort(settings.DnsPort, 1053);
        settings.ApiPort = NormalizePort(settings.ApiPort, 9090);
        return settings;
    }

    private static int NormalizePort(int value, int fallback) => value is >= 1 and <= 65535 ? value : fallback;
}

/// <summary>
/// Loads and saves <see cref="MiniSettings"/> as UTF-8 without BOM and writes
/// atomically through a temporary file.
/// </summary>
public sealed class SettingsStore
{
    public string FilePath { get; }

    public SettingsStore(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) throw new ArgumentException("file path is required", nameof(filePath));
        FilePath = filePath;
    }

    public MiniSettings Load()
    {
        if (!File.Exists(FilePath)) return new MiniSettings();
        try
        {
            var json = File.ReadAllText(FilePath, Encoding.UTF8);
            var loaded = JsonSerializer.Deserialize<MiniSettings>(json, KkJson.Options);
            return MiniSettings.Normalize(loaded);
        }
        catch (JsonException)
        {
            return new MiniSettings();
        }
        catch (IOException)
        {
            return new MiniSettings();
        }
    }

    public void Save(MiniSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var directory = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        var json = JsonSerializer.Serialize(MiniSettings.Normalize(settings), KkJson.Options);
        var temp = FilePath + ".tmp";
        File.WriteAllText(temp, json, new UTF8Encoding(false));
        File.Move(temp, FilePath, overwrite: true);
    }
}
