using System.Text;
using System.Text.Json;
using Kiberkit.Core.Profiles;

namespace Kiberkit.Tests;

public sealed class ProfileInstallerTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "kk-install-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    [Fact]
    public void Install_writes_profile_settings_token_and_features()
    {
        Directory.CreateDirectory(Path.Combine(_root, "data"));
        File.WriteAllText(Path.Combine(_root, "data", "features.json"), """{"warp.rotation":true}""");

        var result = new ProfileInstaller(_root).Install("client7", "proxies: []\n", "device-token");

        Assert.Equal("client7", result.Name);
        Assert.True(File.Exists(result.YamlPath));
        Assert.Equal("proxies: []\n", File.ReadAllText(result.YamlPath));
        Assert.Equal("device-token", File.ReadAllText(result.DeviceTokenPath!));
        Assert.Null(result.BackupDirectory);

        var settings = new Kiberkit.Core.Settings.SettingsStore(Path.Combine(_root, "settings.json")).Load();
        Assert.Equal("client7", settings.Profile);
        Assert.True(settings.SystemProxy);

        using var features = JsonDocument.Parse(File.ReadAllText(Path.Combine(_root, "data", "features.json")));
        Assert.True(features.RootElement.GetProperty("profile.v2").GetBoolean());
        Assert.True(features.RootElement.GetProperty("enrollment").GetBoolean());
        Assert.True(features.RootElement.GetProperty("warp.rotation").GetBoolean());
    }

    [Fact]
    public void Install_writes_yaml_without_bom()
    {
        var result = new ProfileInstaller(_root).Install("client1", "rules: []\n");

        var bytes = File.ReadAllBytes(result.YamlPath);
        Assert.False(bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF);
        Assert.Equal("rules: []\n", Encoding.UTF8.GetString(bytes));
    }

    [Fact]
    public void Install_backs_up_existing_config_and_replaces_old_yaml()
    {
        var oldDir = Path.Combine(_root, "configs", "client7", "profiles");
        Directory.CreateDirectory(oldDir);
        File.WriteAllText(Path.Combine(oldDir, "client7.yaml"), "old: true\n");

        var stamp = new DateTimeOffset(2026, 12, 12, 10, 11, 12, TimeSpan.FromHours(7));
        var result = new ProfileInstaller(_root).Install("client7", "new: true\n", timestamp: stamp);

        Assert.NotNull(result.BackupDirectory);
        Assert.EndsWith("profile-before-enroll-client7-20261212-101112", result.BackupDirectory);
        var backupFile = Directory.GetFiles(result.BackupDirectory!, "*.yaml", SearchOption.AllDirectories).Single();
        Assert.Equal("old: true\n", File.ReadAllText(backupFile));
        Assert.Equal("new: true\n", File.ReadAllText(result.YamlPath));
    }

    [Fact]
    public void Install_sanitizes_invalid_name()
    {
        var result = new ProfileInstaller(_root).Install("bad name!", "proxies: []\n");

        Assert.Equal("client", result.Name);
        Assert.EndsWith(Path.Combine("configs", "client", "profiles", "client.yaml"), result.YamlPath);
    }

    [Fact]
    public void Install_requires_profile_text()
    {
        Assert.Throws<ArgumentException>(() => new ProfileInstaller(_root).Install("client1", "  "));
    }

    [Fact]
    public void Install_recovers_from_invalid_features_json()
    {
        Directory.CreateDirectory(Path.Combine(_root, "data"));
        File.WriteAllText(Path.Combine(_root, "data", "features.json"), "not json");

        new ProfileInstaller(_root).Install("client1", "proxies: []\n");

        using var features = JsonDocument.Parse(File.ReadAllText(Path.Combine(_root, "data", "features.json")));
        Assert.True(features.RootElement.GetProperty("profile.v2").GetBoolean());
    }
}
