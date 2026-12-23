using System.Text.RegularExpressions;

namespace Kiberkit.Core.Runtime;

/// <summary>
/// Builds the mihomo config for Android: the issued profile plus an enabled
/// TUN listener bound to the VpnService file descriptor.
/// </summary>
public static partial class MihomoAndroidConfig
{
    /// <summary>
    /// Keeps the WireGuard UDP mapping alive through mobile NAT/Doze and makes
    /// the peer re-handshake promptly when the session was idle for a long time.
    /// </summary>
    public const int DefaultPersistentKeepaliveSeconds = 25;

    public static string Build(
        string profileText,
        int fileDescriptor,
        string privateKey,
        string secret,
        int proxyPort = 7890,
        int dnsPort = 1053,
        int apiPort = 9090)
    {
        if (fileDescriptor <= 0) throw new ArgumentOutOfRangeException(nameof(fileDescriptor));

        var yaml = RuntimeConfig.Build(profileText, proxyPort, dnsPort, apiPort, secret, privateKey).Yaml;
        yaml = EnsureWireGuardKeepalive(yaml, DefaultPersistentKeepaliveSeconds);

        const string disabledTun = "tun:\r\n  enable: false";

        var enabledTun = string.Join("\r\n", new[]
        {
            "tun:",
            "  enable: true",
            "  stack: gvisor",
            $"  file-descriptor: {fileDescriptor}",
            "  auto-route: false",
            "  auto-detect-interface: false",
            "  dns-hijack:",
            "    - any:53",
        });

        if (!yaml.Contains(disabledTun, StringComparison.Ordinal))
            throw new InvalidOperationException("runtime config has no disabled tun block");

        return yaml.Replace(disabledTun, enabledTun, StringComparison.Ordinal);
    }

    /// <summary>
    /// Adds persistent-keepalive to every WireGuard proxy that does not set it
    /// explicitly. Profiles issued by older servers have no keep-alive, which
    /// lets carrier NAT drop the mapping during sleep without any packet that
    /// would trigger a new handshake.
    /// </summary>
    internal static string EnsureWireGuardKeepalive(string yaml, int seconds)
    {
        if (seconds <= 0) throw new ArgumentOutOfRangeException(nameof(seconds));
        if (string.IsNullOrEmpty(yaml)) return yaml;

        var newline = yaml.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" : "\n";
        var lines = yaml.Split(newline, StringSplitOptions.None);
        var output = new List<string>(lines.Length + 2);
        List<string>? block = null;
        var inProxies = false;
        var itemIndent = -1;

        void FlushBlock()
        {
            if (block is null) return;
            EmitProxyBlock(output, block, seconds);
            block = null;
        }

        foreach (var line in lines)
        {
            var topLevel = TopKeyRegex().IsMatch(line);
            if (topLevel)
            {
                FlushBlock();
                inProxies = ProxiesKeyRegex().IsMatch(line);
                itemIndent = -1;
                output.Add(line);
                continue;
            }

            if (!inProxies)
            {
                output.Add(line);
                continue;
            }

            if (ProxyItemRegex().IsMatch(line))
            {
                var indent = line.Length - line.TrimStart().Length;
                if (itemIndent < 0) itemIndent = indent;
                if (indent == itemIndent)
                {
                    FlushBlock();
                    block = new List<string>();
                }
            }

            if (block is null)
            {
                output.Add(line);
            }
            else
            {
                block.Add(line);
            }
        }

        FlushBlock();
        return string.Join(newline, output);
    }

    private static void EmitProxyBlock(List<string> output, List<string> block, int seconds)
    {
        var flowStyle = block.Count > 0 && block[0].TrimStart().StartsWith("- {", StringComparison.Ordinal);
        if (flowStyle || block.Any(IsWireGuardType) is false || block.Any(IsKeepaliveKey))
        {
            output.AddRange(block);
            return;
        }

        var inserted = false;
        foreach (var line in block)
        {
            output.Add(line);
            if (inserted || !IsWireGuardType(line)) continue;

            var leading = line[..(line.Length - line.TrimStart().Length)];
            var indent = line.TrimStart().StartsWith("-", StringComparison.Ordinal)
                ? leading + "  "
                : leading;
            output.Add($"{indent}persistent-keepalive: {seconds}");
            inserted = true;
        }
    }

    private static bool IsWireGuardType(string line)
    {
        var trimmed = line.TrimStart().TrimStart('-').Trim();
        return trimmed.StartsWith("type:", StringComparison.OrdinalIgnoreCase) &&
               trimmed["type:".Length..].Trim().Trim('"', '\'').Equals("wireguard", StringComparison.OrdinalIgnoreCase);
    }

    private static bool IsKeepaliveKey(string line)
    {
        var trimmed = line.TrimStart().TrimStart('-').Trim();
        return trimmed.StartsWith("persistent-keepalive:", StringComparison.OrdinalIgnoreCase) ||
               trimmed.StartsWith("persistent_keepalive:", StringComparison.OrdinalIgnoreCase);
    }

    [GeneratedRegex(@"^[A-Za-z0-9_-]+\s*:")]
    private static partial Regex TopKeyRegex();

    [GeneratedRegex(@"^proxies\s*:")]
    private static partial Regex ProxiesKeyRegex();

    [GeneratedRegex(@"^\s*-\s+\S")]
    private static partial Regex ProxyItemRegex();
}
