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
    public void Build_rejects_bad_fd()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            MihomoAndroidConfig.Build("a: b", 0, WireGuardKeys.Generate().PrivateKey, "s"));
    }
}
