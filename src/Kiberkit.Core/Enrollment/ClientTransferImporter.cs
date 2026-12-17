using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Kiberkit.Core.Crypto;
using Kiberkit.Core.Json;
using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Enrollment;

public sealed record ClientTransferImportResult(
    string Name,
    string YamlPath,
    string? DeviceTokenPath,
    bool HasControlUrl,
    string? ControlUrl,
    string? TargetServer,
    int? Slot,
    string? Ip);

/// <summary>
/// Applies an admin transfer package (transfers/*.json) on the same client:
/// checks that the package's WG public key matches the local private key,
/// installs the target server profile/device token, stores control_url and
/// marks the enrollment state approved. No private key travels in the package.
/// </summary>
public static class ClientTransferImporter
{
    public static ClientTransferImportResult ImportFile(string root, string packagePath)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        if (string.IsNullOrWhiteSpace(packagePath) || !File.Exists(packagePath))
            throw new FileNotFoundException("пакет переноса не найден", packagePath);
        return ImportJson(root, File.ReadAllText(packagePath, Encoding.UTF8));
    }

    public static ClientTransferImportResult ImportJson(string root, string json)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        if (string.IsNullOrWhiteSpace(json)) throw new InvalidOperationException("пустой пакет переноса");

        ClientTransferPackage? package;
        try
        {
            package = JsonSerializer.Deserialize<ClientTransferPackage>(json, KkJson.Options);
        }
        catch (JsonException ex)
        {
            throw new InvalidOperationException("некорректный JSON пакета переноса: " + ex.Message);
        }
        if (package is null) throw new InvalidOperationException("пустой пакет переноса");
        if (package.Schema != 1) throw new InvalidOperationException("неподдерживаемая версия пакета переноса");

        var name = package.Name?.Trim() ?? string.Empty;
        if (!Regex.IsMatch(name, "^[A-Za-z0-9_-]{1,40}$"))
            throw new InvalidOperationException("некорректное имя клиента в пакете переноса");
        if (string.IsNullOrWhiteSpace(package.Profile))
            throw new InvalidOperationException("в пакете переноса нет профиля");
        if (string.IsNullOrWhiteSpace(package.DeviceToken))
            throw new InvalidOperationException("в пакете переноса нет device_token");
        if (!WireGuardKeys.IsValid(package.PublicKey))
            throw new InvalidOperationException("некорректный public_key в пакете переноса");

        var keyPath = Path.Combine(root, "data", "wg-private.key");
        if (!File.Exists(keyPath))
            throw new InvalidOperationException("нет локального ключа data/wg-private.key — пакет переноса применяется только на том же клиенте");
        var privateKey = File.ReadAllText(keyPath, Encoding.UTF8).Trim();
        string localPublic;
        try
        {
            localPublic = WireGuardKeys.PublicKeyFromPrivate(privateKey);
        }
        catch (ArgumentException)
        {
            throw new InvalidOperationException("локальный ключ data/wg-private.key некорректен");
        }
        if (!string.Equals(localPublic, package.PublicKey.Trim(), StringComparison.Ordinal))
            throw new InvalidOperationException("пакет переноса выдан другому клиенту (public_key не совпадает с локальным ключом)");

        string? controlUrl = null;
        if (!string.IsNullOrWhiteSpace(package.ControlUrl))
        {
            controlUrl = ClientControlUrl.Normalize(package.ControlUrl);
            if (controlUrl is null) throw new InvalidOperationException("control_url в пакете переноса должен быть https");
        }

        string? certPin = null;
        if (!string.IsNullOrWhiteSpace(package.CertPin))
        {
            certPin = CertPin.Normalize(package.CertPin)
                ?? throw new InvalidOperationException("cert_pin в пакете переноса должен быть SHA-256 (64 hex)");
        }

        var install = new ProfileInstaller(root).Install(
            name, package.Profile!, package.DeviceToken!.Trim(), controlUrl: controlUrl, certPin: certPin);
        if (controlUrl is not null)
            new ClientServerSettingsStore(root).Save(controlUrl, certPin, package.TargetServer);

        new EnrollmentStateStore(Path.Combine(root, "data", "enrollment.json")).Save(new EnrollmentState
        {
            RequestId = string.Empty,
            PendingToken = string.Empty,
            Name = install.Name,
            Status = "approved",
            Created = DateTimeOffset.Now.ToString("o"),
        });

        return new ClientTransferImportResult(
            install.Name, install.YamlPath, install.DeviceTokenPath,
            controlUrl is not null, controlUrl,
            package.TargetServer?.Trim(), package.Slot, package.Ip?.Trim());
    }
}
