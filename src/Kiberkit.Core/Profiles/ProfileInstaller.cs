using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Settings;

namespace Kiberkit.Core.Profiles;

public sealed record ProfileInstallResult(string Name, string YamlPath, string? DeviceTokenPath, string? BackupDirectory, string? CertPin = null);

/// <summary>
/// Installs an issued profile the same way the PowerShell client does:
/// backup the previous config, write the YAML without BOM, store the device
/// token, switch settings.profile and merge data/features.json.
/// </summary>
public sealed partial class ProfileInstaller
{
    private readonly string _root;

    public ProfileInstaller(string root)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        _root = root;
    }

    public string Root => _root;

    public ProfileInstallResult Install(
        string name,
        string profileText,
        string? deviceToken = null,
        DateTimeOffset? timestamp = null,
        string? controlUrl = null,
        string? certPin = null)
    {
        if (string.IsNullOrWhiteSpace(profileText)) throw new ArgumentException("profile text is required", nameof(profileText));
        var normalizedControl = ClientControlUrl.Normalize(controlUrl);
        if (!string.IsNullOrWhiteSpace(controlUrl) && normalizedControl is null)
            throw new ArgumentException("controlUrl must be https or loopback http", nameof(controlUrl));
        var normalizedPin = string.IsNullOrWhiteSpace(certPin) ? null : CertPin.Normalize(certPin)
            ?? throw new ArgumentException("certPin must be a 64-character SHA-256 hex string", nameof(certPin));

        var safeName = SanitizeName(name);
        var configDir = Path.Combine(_root, "configs", safeName);
        var profilesDir = Path.Combine(configDir, "profiles");

        string? backupDir = null;
        if (Directory.Exists(configDir))
        {
            var stamp = (timestamp ?? DateTimeOffset.Now).ToString("yyyyMMdd-HHmmss");
            backupDir = Path.Combine(_root, "backups", $"profile-before-enroll-{safeName}-{stamp}");
            Directory.CreateDirectory(Path.GetDirectoryName(backupDir)!);
            CopyDirectory(configDir, backupDir);
        }

        Directory.CreateDirectory(profilesDir);
        foreach (var old in Directory.EnumerateFiles(profilesDir, "*.yaml")) File.Delete(old);

        var yamlPath = Path.Combine(profilesDir, safeName + ".yaml");
        File.WriteAllText(yamlPath, profileText, new UTF8Encoding(false));

        string? tokenPath = null;
        if (!string.IsNullOrWhiteSpace(deviceToken))
        {
            tokenPath = Path.Combine(configDir, "device-token.txt");
            File.WriteAllText(tokenPath, deviceToken, new UTF8Encoding(false));
        }

        var controlPath = Path.Combine(configDir, ClientControlUrl.FileName);
        if (normalizedControl is not null)
            File.WriteAllText(controlPath, normalizedControl, new UTF8Encoding(false));
        else if (File.Exists(controlPath))
            File.Delete(controlPath);

        var pinPath = Path.Combine(configDir, CertPin.FileName);
        if (normalizedPin is not null)
            File.WriteAllText(pinPath, normalizedPin, new UTF8Encoding(false));
        else if (File.Exists(pinPath))
            File.Delete(pinPath);

        var settingsStore = new SettingsStore(Path.Combine(_root, "settings.json"));
        var settings = settingsStore.Load();
        settings.Profile = safeName;
        settings.SystemProxy = true;
        settingsStore.Save(settings);

        MergeFeatures(Path.Combine(_root, "data", "features.json"));

        return new ProfileInstallResult(safeName, yamlPath, tokenPath, backupDir, normalizedPin);
    }

    public static string SanitizeName(string? name) =>
        !string.IsNullOrWhiteSpace(name) && ValidNameRegex().IsMatch(name) ? name : "client";

    [GeneratedRegex("^[A-Za-z0-9_-]{1,40}$")]
    private static partial Regex ValidNameRegex();

    private static void MergeFeatures(string path)
    {
        JsonObject features = new();
        if (File.Exists(path))
        {
            try
            {
                if (JsonNode.Parse(File.ReadAllText(path, Encoding.UTF8)) is JsonObject existing) features = existing;
            }
            catch (JsonException)
            {
            }
        }

        features["profile.v2"] = true;
        features["enrollment"] = true;

        var directory = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        var temp = path + ".tmp";
        File.WriteAllText(temp, features.ToJsonString(), new UTF8Encoding(false));
        File.Move(temp, path, overwrite: true);
    }

    private static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (var file in Directory.EnumerateFiles(source))
        {
            File.Copy(file, Path.Combine(destination, Path.GetFileName(file)), overwrite: true);
        }

        foreach (var dir in Directory.EnumerateDirectories(source))
        {
            CopyDirectory(dir, Path.Combine(destination, Path.GetFileName(dir)));
        }
    }
}
