using Kiberkit.Core.Crypto;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Tests;

public sealed class MihomoAndroidConfigTests
{
    [Fact]
    public void Build_enables_tun_with_fd_and_gvisor()
    {
        var (privateKey, publicKey) = WireGuardKeys.Generate();
        var profile = $$"""
            mode: rule
            proxies:
            - name: VPS
              type: wireguard
              server: 46.226.165.226
              port: 51821
              ip: 10.8.2.22/24
              mtu: 1280
              public-key: "{{publicKey}}"
              private-key: __KK_LOCAL_KEY__
            rules:
            - MATCH,DIRECT
            """;

        var config = MihomoAndroidConfig.Build(profile, 42, privateKey, "secret");

        Assert.Contains("file-descriptor: 42", config);
        Assert.Contains("stack: gvisor", config);
        Assert.Contains("dns-hijack:", config);
        Assert.Contains("auto-route: false", config);
        Assert.Contains("mixed-port: 7890", config);
        Assert.DoesNotContain("tun:\r\n  enable: false", config);
    }

    [Fact]
    public void Build_adds_persistent_keepalive_to_wireguard_proxies_only()
    {
        var (privateKey, publicKey) = WireGuardKeys.Generate();
        var profile = $$"""
            mode: rule
            proxies:
            - name: "VPS"
              type: wireguard
              server: 46.226.165.226
              port: 51821
              ip: 10.8.2.22/24
              mtu: 1280
              public-key: "{{publicKey}}"
              private-key: __KK_LOCAL_KEY__
            - name: WARP
              type: masque
              server: 162.159.198.2
              port: 443
              private-key: "__KK_WARP_PRIVATE_KEY__"
              public-key: "key"
            rules:
            - MATCH,DIRECT
            """;

        var config = MihomoAndroidConfig.Build(profile, 42, privateKey, "secret");

        Assert.Contains("type: wireguard\r\n  persistent-keepalive: 25\r\n", config);
        Assert.Equal(1, CountOccurrences(config, "persistent-keepalive:"));
    }

    [Fact]
    public void Build_keeps_explicit_persistent_keepalive_and_nested_peer_list()
    {
        var (privateKey, publicKey) = WireGuardKeys.Generate();
        var profile = $$"""
            mode: rule
            proxies:
            - name: "VPS"
              type: wireguard
              persistent-keepalive: 15
              server: 46.226.165.226
              port: 51821
              ip: 10.8.2.22/24
              public-key: "{{publicKey}}"
              private-key: __KK_LOCAL_KEY__
              peers:
              - public-key: "{{publicKey}}"
                allowed-ips: ["0.0.0.0/0"]
            rules:
            - MATCH,DIRECT
            """;

        var config = MihomoAndroidConfig.Build(profile, 42, privateKey, "secret");

        Assert.Contains("persistent-keepalive: 15", config);
        Assert.DoesNotContain("persistent-keepalive: 25", config);
        Assert.Equal(1, CountOccurrences(config, "persistent-keepalive:"));
    }

    private static int CountOccurrences(string text, string value)
    {
        var count = 0;
        var index = 0;
        while ((index = text.IndexOf(value, index, StringComparison.Ordinal)) >= 0)
        {
            count++;
            index += value.Length;
        }
        return count;
    }

    [Fact]
    public void Build_rejects_bad_fd()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            MihomoAndroidConfig.Build("a: b", 0, WireGuardKeys.Generate().PrivateKey, "s"));
    }
}
