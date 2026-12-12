using System.Text;
using System.Text.Json;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Admin;

public sealed class AdminSettingsStore
{
    public string FilePath { get; }

    public AdminSettingsStore(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) throw new ArgumentException("file path is required", nameof(filePath));
        FilePath = filePath;
    }

    public AdminSettings Load()
    {
        if (!File.Exists(FilePath)) return new AdminSettings();
        try
        {
            var json = File.ReadAllText(FilePath, Encoding.UTF8);
            return AdminSettings.Normalize(JsonSerializer.Deserialize<AdminSettings>(json, KkJson.Options));
        }
        catch (JsonException)
        {
            return new AdminSettings();
        }
        catch (IOException)
        {
            return new AdminSettings();
        }
    }

    public void Save(AdminSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var directory = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        var json = JsonSerializer.Serialize(AdminSettings.Normalize(settings), KkJson.Options);
        var temp = FilePath + ".tmp";
        File.WriteAllText(temp, json, new UTF8Encoding(false));
        File.Move(temp, FilePath, overwrite: true);
    }
}
