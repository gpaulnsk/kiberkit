using Kiberkit.Core.Crypto;
using Kiberkit.Core.WireGuard;

namespace Kiberkit.Tests;

public sealed class WireGuardUapiTests
{
    private static string Profile(string publicKey) => $$"""
        mixed-port: 7890
        proxies:
        - name: "Амстердам_Нидерланды"
          type: masque
          server: 162.159.198.2
          port: 443
        - name: "VPS"
          type: wireguard
          server: 46.226.165.226
          port: 51821
          ip: 10.8.2.22/24
          mtu: 1280
          public-key: "{{publicKey}}"
          private-key: __KK_LOCAL_KEY__
          amnezia-wg-option:
            jc: 6
            jmin: 10
            jmax: 50
            s1: 70
            s4: 12
            h1: 1
            h4: 4
        rules:
        - MATCH,WARP
        """;

    [Fact]
    public void ParseProfile_extracts_wireguard_peer()
    {
        var (_, publicKey) = WireGuardKeys.Generate();

        var peer = WireGuardUapi.ParseProfile(Profile(publicKey));

        Assert.Equal("46.226.165.226", peer.Server);
        Assert.Equal(51821, peer.Port);
        Assert.Equal(publicKey, peer.PublicKey);
        Assert.Equal("10.8.2.22/24", peer.AddressCidr);
        Assert.Equal(1280, peer.Mtu);
        Assert.Equal(6, peer.AmneziaOptions["jc"]);
        Assert.Equal(12, peer.AmneziaOptions["s4"]);
        Assert.Equal(4, peer.AmneziaOptions["h4"]);
    }

    [Fact]
    public void Build_uses_hex_keys_and_uapi_fields()
    {
        var (privateKey, publicKey) = WireGuardKeys.Generate();
        var peer = WireGuardUapi.ParseProfile(Profile(publicKey));

        var uapi = WireGuardUapi.Build(peer, privateKey);

        Assert.Contains($"private_key={WireGuardUapi.ToHex(privateKey)}", uapi);
        Assert.Contains($"public_key={WireGuardUapi.ToHex(publicKey)}", uapi);
        Assert.Contains("endpoint=46.226.165.226:51821", uapi);
        Assert.Contains("allowed_ip=0.0.0.0/0", uapi);
        Assert.Contains("persistent_keepalive_interval=25", uapi);
        Assert.Contains("jc=6", uapi);
        Assert.Contains("replace_peers=true", uapi);
        Assert.DoesNotContain("s4=", uapi);
        Assert.Equal(64, WireGuardUapi.ToHex(privateKey).Length);
    }

    [Fact]
    public void ParseProfile_requires_wireguard_proxy()
    {
        Assert.Throws<FormatException>(() => WireGuardUapi.ParseProfile("proxies:\n- name: x\n  type: http\n"));
    }

    [Fact]
    public void Build_rejects_bad_private_key()
    {
        var peer = WireGuardUapi.ParseProfile(Profile(WireGuardKeys.Generate().PublicKey));

        Assert.Throws<ArgumentException>(() => WireGuardUapi.Build(peer, "bad"));
    }
}
