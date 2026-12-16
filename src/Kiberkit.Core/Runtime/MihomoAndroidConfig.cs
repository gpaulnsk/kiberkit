namespace Kiberkit.Core.Runtime;

/// <summary>
/// Builds the mihomo config for Android: the issued profile plus an enabled
/// TUN listener bound to the VpnService file descriptor.
/// </summary>
public static class MihomoAndroidConfig
{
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
}
