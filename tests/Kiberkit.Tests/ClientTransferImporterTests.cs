using System.Text.Json;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Json;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Settings;

namespace Kiberkit.Tests;

public sealed class ClientTransferImporterTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "kk-transfer-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private string CreateLocalKey()
    {
        Directory.CreateDirectory(Path.Combine(_root, "data"));
        var (privateKey, publicKey) = WireGuardKeys.Generate();
        File.WriteAllText(Path.Combine(_root, "data", "wg-private.key"), privateKey);
        return publicKey;
    }

    private static string PackageJson(string publicKey, string name = "client7", string? controlUrl = "https://new.example/")
    {
        var package = new ClientTransferPackage
        {
            Schema = 1,
            Name = name,
            MachineId = "machine-1",
            PublicKey = publicKey,
            TargetServer = "Server 2",
            ControlUrl = controlUrl,
            Slot = 33,
            Ip = "10.8.2.33",
            Profile = "rules:\n  - MATCH,DIRECT\n",
            DeviceToken = "device-token-new",
        };
        return JsonSerializer.Serialize(package, KkJson.Options);
    }

    [Fact]
    public void Import_writes_profile_token_control_url_and_marks_enrollment_approved()
    {
        var publicKey = CreateLocalKey();
        var packagePath = Path.Combine(_root, "transfer.json");
        File.WriteAllText(packagePath, PackageJson(publicKey));

        var result = ClientTransferImporter.ImportFile(_root, packagePath);

        Assert.Equal("client7", result.Name);
        Assert.True(result.HasControlUrl);
        Assert.Equal("https://new.example/", result.ControlUrl);
        Assert.Equal("Server 2", result.TargetServer);
        Assert.Equal(33, result.Slot);
        Assert.Equal("10.8.2.33", result.Ip);
        Assert.True(File.Exists(result.YamlPath));
        Assert.Equal("device-token-new", File.ReadAllText(result.DeviceTokenPath!));
        Assert.Equal("https://new.example/", ClientControlUrl.Read(_root, "client7")!.AbsoluteUri);

        var settings = new SettingsStore(Path.Combine(_root, "settings.json")).Load();
        Assert.Equal("client7", settings.Profile);
        Assert.True(settings.SystemProxy);

        var state = new EnrollmentStateStore(Path.Combine(_root, "data", "enrollment.json")).Load();
        Assert.NotNull(state);
        Assert.Equal("approved", state!.Status);
        Assert.Equal("client7", state.Name);
    }

    [Fact]
    public void Import_rejects_package_for_another_client()
    {
        CreateLocalKey();
        var (_, otherPublic) = WireGuardKeys.Generate();

        var ex = Assert.Throws<InvalidOperationException>(() =>
            ClientTransferImporter.ImportJson(_root, PackageJson(otherPublic)));

        Assert.Contains("другому клиенту", ex.Message);
        Assert.False(File.Exists(Path.Combine(_root, "configs", "client7", "profiles", "client7.yaml")));
    }

    [Fact]
    public void Import_rejects_plain_http_control_url()
    {
        var publicKey = CreateLocalKey();

        var ex = Assert.Throws<InvalidOperationException>(() =>
            ClientTransferImporter.ImportJson(_root, PackageJson(publicKey, controlUrl: "http://remote.example/")));

        Assert.Contains("https", ex.Message);
    }

    [Fact]
    public void Import_requires_local_private_key()
    {
        var (_, publicKey) = WireGuardKeys.Generate();

        var ex = Assert.Throws<InvalidOperationException>(() =>
            ClientTransferImporter.ImportJson(_root, PackageJson(publicKey)));

        Assert.Contains("локального ключа", ex.Message);
    }

    [Fact]
    public void Install_without_control_url_removes_previous_transfer_url()
    {
        var publicKey = CreateLocalKey();
        ClientTransferImporter.ImportJson(_root, PackageJson(publicKey));
        Assert.NotNull(ClientControlUrl.Read(_root, "client7"));

        new ProfileInstaller(_root).Install("client7", "rules: []\n");

        Assert.Null(ClientControlUrl.Read(_root, "client7"));
        Assert.False(File.Exists(Path.Combine(_root, "configs", "client7", "control-url.txt")));
    }
}
