using System.Text;
using System.Text.Json;
using Kiberkit.Core.Settings;

namespace Kiberkit.Tests;

public sealed class SettingsStoreTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "kk-settings-" + Guid.NewGuid().ToString("N"));

    private string FilePath => Path.Combine(_dir, "settings.json");

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    [Fact]
    public void Load_missing_file_returns_defaults()
    {
        var settings = new SettingsStore(FilePath).Load();

        Assert.Equal("client1", settings.Profile);
        Assert.True(settings.SystemProxy);
        Assert.True(settings.AutoStartCore);
        Assert.Equal(7890, settings.ProxyPort);
        Assert.Equal(1053, settings.DnsPort);
        Assert.Equal(9090, settings.ApiPort);
        Assert.Equal("rule", settings.Mode);
    }

    [Fact]
    public void Load_partial_json_merges_defaults()
    {
        Directory.CreateDirectory(_dir);
        File.WriteAllText(FilePath, """{"profile":"client7","systemProxy":false,"proxyPort":0}""");

        var settings = new SettingsStore(FilePath).Load();

        Assert.Equal("client7", settings.Profile);
        Assert.False(settings.SystemProxy);
        Assert.True(settings.AutoStartCore);
        Assert.Equal(7890, settings.ProxyPort);
    }

    [Fact]
    public void Save_roundtrip_uses_camel_case_without_bom()
    {
        var store = new SettingsStore(FilePath);
        var original = new ClientSettings
        {
            Profile = "client9",
            SystemProxy = false,
            AutoStartCore = true,
            ProxyPort = 7891,
            DnsPort = 1054,
            ApiPort = 9091,
            Mode = "GLOBAL",
        };

        store.Save(original);
        var reloaded = store.Load();

        Assert.Equal("client9", reloaded.Profile);
        Assert.False(reloaded.SystemProxy);
        Assert.Equal(7891, reloaded.ProxyPort);
        Assert.Equal("global", reloaded.Mode);

        var bytes = File.ReadAllBytes(FilePath);
        Assert.False(bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF);

        var text = Encoding.UTF8.GetString(bytes);
        using var document = JsonDocument.Parse(text);
        Assert.True(document.RootElement.TryGetProperty("systemProxy", out _));
        Assert.False(document.RootElement.TryGetProperty("SystemProxy", out _));
    }

    [Fact]
    public void Normalize_falls_back_on_invalid_mode_and_ports()
    {
        var settings = ClientSettings.Normalize(new ClientSettings
        {
            Profile = "  ",
            Mode = "turbo",
            ProxyPort = 70000,
            DnsPort = -1,
            ApiPort = 0,
        });

        Assert.Equal("client1", settings.Profile);
        Assert.Equal("rule", settings.Mode);
        Assert.Equal(7890, settings.ProxyPort);
        Assert.Equal(1053, settings.DnsPort);
        Assert.Equal(9090, settings.ApiPort);
    }

    [Fact]
    public void Load_invalid_json_returns_defaults()
    {
        Directory.CreateDirectory(_dir);
        File.WriteAllText(FilePath, "not json at all");

        var settings = new SettingsStore(FilePath).Load();

        Assert.Equal("client1", settings.Profile);
    }
}
