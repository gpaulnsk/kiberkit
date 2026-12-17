using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Enrollment;

public sealed record TlsSyncOutcome(bool Changed, string ServerUrl, string CertPin, string Status);

/// <summary>
/// Checks the current server certificate generation during client startup/update, verifies a
/// new certificate by its pin and switches the profile to the new URL/pin when valid.
/// </summary>
public static class ServerTlsSync
{
    public static Task<TlsSyncOutcome> CheckinAsync(
        string root,
        string? profile,
        string deviceToken,
        string? envOverride = null,
        CancellationToken ct = default) =>
        CheckinAsync(root, profile, deviceToken, envOverride, null, ct);

    /// <summary>Test seam: clientFactory creates a client for a server URL and certificate pin.</summary>
    public static async Task<TlsSyncOutcome> CheckinAsync(
        string root,
        string? profile,
        string deviceToken,
        string? envOverride,
        Func<Uri, string, EnrollmentClient>? clientFactory,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        var connection = ClientControlUrl.Resolve(envOverride, root, profile);
        var oldUrl = connection.BaseUri.AbsoluteUri.TrimEnd('/');
        var oldPin = connection.Pin;
        clientFactory ??= EnrollmentClient.CreatePinned;

        var client = clientFactory(connection.BaseUri, oldPin);
        var response = await client.CheckinAsync(deviceToken, ct).ConfigureAwait(false);
        var current = response.Tls?.Current;
        if (current is null) return new TlsSyncOutcome(false, oldUrl, oldPin, "no tls info");
        var newUri = ClientControlUrl.Parse(current.Url);
        if (newUri is null) throw new EnrollmentException("server returned an invalid control url");
        var newUrl = newUri.AbsoluteUri.TrimEnd('/');
        var newPin = string.IsNullOrWhiteSpace(current.CertPin) ? string.Empty : CertPin.Normalize(current.CertPin)
            ?? throw new EnrollmentException("server returned an invalid certificate pin");

        var sameServer = string.Equals(oldUrl, newUrl, StringComparison.OrdinalIgnoreCase);
        var samePin = string.Equals(oldPin, newPin, StringComparison.Ordinal);
        if (sameServer && samePin)
            return new TlsSyncOutcome(false, oldUrl, oldPin, "current");

        // Verify the new server before touching the profile files: the TLS handshake must
        // succeed against the announced pin and /api/v2/info must report the same pin.
        var newClient = clientFactory(newUri, newPin);
        var info = await newClient.GetInfoAsync(ct).ConfigureAwait(false);
        var infoPin = string.IsNullOrWhiteSpace(info.Tls?.Current?.CertPin) ? string.Empty : CertPin.Normalize(info.Tls?.Current?.CertPin) ?? string.Empty;
        if (!string.Equals(infoPin, newPin, StringComparison.Ordinal))
            throw new EnrollmentException("new server certificate pin mismatch");
        if (info.Tls?.Current?.Url is { Length: > 0 } infoUrl && ClientControlUrl.Parse(infoUrl) is { } infoUri &&
            !string.Equals(infoUri.AbsoluteUri.TrimEnd('/'), newUrl, StringComparison.OrdinalIgnoreCase))
            throw new EnrollmentException("new server url mismatch");

        if (!string.IsNullOrWhiteSpace(profile))
            ClientControlUrl.WriteConnection(root, profile, newUrl, newPin);
        new ClientServerSettingsStore(root).Save(newUrl, newPin, connection.Name);

        // Check in on the new generation so the server can retire the old certificate
        // once every active client has switched.
        await newClient.CheckinAsync(deviceToken, ct).ConfigureAwait(false);
        return new TlsSyncOutcome(true, newUrl, newPin, "switched");
    }
}
