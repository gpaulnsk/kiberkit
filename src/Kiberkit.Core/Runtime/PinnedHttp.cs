using System.Net.Http;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;

namespace Kiberkit.Core.Runtime;

/// <summary>Creates HttpClients that either validate the public CA chain (no pin) or pin the server certificate SHA-256.</summary>
public static class PinnedHttp
{
    public static HttpClient CreateClient(string? pin, TimeSpan? timeout = null)
    {
        var normalizedPin = string.IsNullOrWhiteSpace(pin)
            ? null
            : CertPin.Normalize(pin) ?? throw new ArgumentException("cert pin must be a 64-character SHA-256 hex string", nameof(pin));

        HttpMessageHandler handler;
        if (normalizedPin is null)
        {
            handler = new HttpClientHandler();
        }
        else
        {
            handler = new SocketsHttpHandler
            {
                ConnectTimeout = TimeSpan.FromSeconds(12),
                SslOptions = new SslClientAuthenticationOptions
                {
                    RemoteCertificateValidationCallback = (_, certificate, _, _) =>
                        ValidatePin(certificate, normalizedPin),
                },
            };
        }
        return new HttpClient(handler) { Timeout = timeout ?? TimeSpan.FromSeconds(30) };
    }

    public static bool ValidatePin(X509Certificate? certificate, string? pin)
    {
        var normalizedPin = CertPin.Normalize(pin);
        if (normalizedPin is null || certificate is null) return false;
        if (certificate is X509Certificate2 cert2)
        {
            var now = DateTime.UtcNow;
            if (now < cert2.NotBefore.ToUniversalTime() || now > cert2.NotAfter.ToUniversalTime()) return false;
        }
        var actual = CertPin.FromCertificate(certificate.GetRawCertData());
        return actual is not null && string.Equals(actual, normalizedPin, StringComparison.OrdinalIgnoreCase);
    }
}
