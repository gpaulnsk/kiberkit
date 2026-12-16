using System.Text.RegularExpressions;
using Kiberkit.Core.Profiles;

namespace Kiberkit.Core.Runtime;

public sealed record RuntimeConfigResult(string Yaml, bool DnsListenFound);

/// <summary>
/// Builds the runtime mihomo config the same way New-MiniRuntimeConfig does:
/// strip TUN and listener keys from the issued profile, force local ports,
/// the external controller and API secret, keep the rest of the profile.
/// </summary>
public static partial class RuntimeConfig
{
    public static RuntimeConfigResult Build(
        string profileText,
        int proxyPort,
        int dnsPort,
        int apiPort,
        string secret,
        string? localKey = null)
    {
        ArgumentNullException.ThrowIfNull(profileText);
        if (proxyPort is < 1 or > 65535) throw new ArgumentOutOfRangeException(nameof(proxyPort));
        if (dnsPort is < 1 or > 65535) throw new ArgumentOutOfRangeException(nameof(dnsPort));
        if (apiPort is < 1 or > 65535) throw new ArgumentOutOfRangeException(nameof(apiPort));
        if (string.IsNullOrWhiteSpace(secret) || secret.Any(char.IsWhiteSpace))
            throw new ArgumentException("secret must be a single non-empty token", nameof(secret));

        var text = profileText.TrimStart('\uFEFF');
        if (text.Contains(ProfileV2.LocalKeyPlaceholder, StringComparison.Ordinal))
        {
            if (string.IsNullOrWhiteSpace(localKey))
                throw new InvalidOperationException("profile requires a local key");
            if (localKey.Any(char.IsWhiteSpace))
                throw new ArgumentException("local key must be a single token", nameof(localKey));
            text = text.Replace(ProfileV2.LocalKeyPlaceholder, localKey, StringComparison.Ordinal);
        }

        var output = new List<string>();
        var inDns = false;
        var inTun = false;
        var dnsListen = false;

        foreach (var raw in text.Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            var top = TopKeyRegex().IsMatch(line);
            if (top)
            {
                inDns = DnsRegex().IsMatch(line);
                inTun = TunRegex().IsMatch(line);
            }

            if (inTun) continue;
            if (top && DropKeyRegex().IsMatch(line)) continue;

            var current = line;
            if (inDns && DnsListenRegex().IsMatch(current))
            {
                current = $"  listen: 127.0.0.1:{dnsPort}";
                dnsListen = true;
            }

            output.Add(current);
            if (top && RulesKeyRegex().IsMatch(current))
            {
                // Rule-providers live on the kit site; never depend on WARP to fetch them.
                output.Add("  - DOMAIN-SUFFIX,kiberkit.duckdns.org,DIRECT");
                // Update manifests and release assets must not go through WARP/VPS.
                output.Add("  - DOMAIN-SUFFIX,github.com,DIRECT");
                output.Add("  - DOMAIN-SUFFIX,githubusercontent.com,DIRECT");
                // WARP is unreliable on mobile; video and speed tests go via the VPS.
                output.Add("  - RULE-SET,youtube,ChatGPT-Швеция");
                output.Add("  - RULE-SET,telegram,ChatGPT-Швеция");
                output.Add("  - DOMAIN-SUFFIX,speedtest.net,ChatGPT-Швеция");
                output.Add("  - DOMAIN-SUFFIX,ookla.com,ChatGPT-Швеция");
            }
        }

        var header = new[]
        {
            $"mixed-port: {proxyPort}",
            "allow-lan: false",
            "bind-address: 127.0.0.1",
            $"external-controller: 127.0.0.1:{apiPort}",
            $"secret: {secret}",
            "log-level: info",
            "tun:",
            "  enable: false",
        };

        return new RuntimeConfigResult(string.Join("\r\n", header.Concat(output)), dnsListen);
    }

    [GeneratedRegex(@"^[A-Za-z0-9_-]+\s*:")]
    private static partial Regex TopKeyRegex();

    [GeneratedRegex(@"^dns\s*:", RegexOptions.IgnoreCase)]
    private static partial Regex DnsRegex();

    [GeneratedRegex(@"^tun\s*:", RegexOptions.IgnoreCase)]
    private static partial Regex TunRegex();

    [GeneratedRegex(@"^(mixed-port|allow-lan|bind-address|external-controller|external-ui|secret|log-level)\s*:", RegexOptions.IgnoreCase)]
    private static partial Regex DropKeyRegex();

    [GeneratedRegex(@"^\s+listen\s*:")]
    private static partial Regex DnsListenRegex();

    [GeneratedRegex(@"^rules\s*:", RegexOptions.IgnoreCase)]
    private static partial Regex RulesKeyRegex();
}
