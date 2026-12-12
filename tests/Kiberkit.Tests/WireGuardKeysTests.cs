using Kiberkit.Core.Crypto;

namespace Kiberkit.Tests;

public sealed class WireGuardKeysTests
{
    [Fact]
    public void Generate_returns_valid_pair_and_derives_public()
    {
        var (privateKey, publicKey) = WireGuardKeys.Generate();

        Assert.True(WireGuardKeys.IsValid(privateKey));
        Assert.True(WireGuardKeys.IsValid(publicKey));
        Assert.Equal(32, Convert.FromBase64String(privateKey).Length);
        Assert.Equal(publicKey, WireGuardKeys.PublicKeyFromPrivate(privateKey));
        Assert.NotEqual(privateKey, publicKey);
    }

    [Fact]
    public void Generate_clamps_private_key()
    {
        for (var i = 0; i < 16; i++)
        {
            var (privateKey, _) = WireGuardKeys.Generate();
            var bytes = Convert.FromBase64String(privateKey);

            Assert.Equal(0, bytes[0] & 7);
            Assert.Equal(0, bytes[31] & 128);
            Assert.Equal(64, bytes[31] & 64);
        }
    }

    [Fact]
    public void PublicKeyFromPrivate_matches_rfc7748_vector()
    {
        var privateKey = FromHex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");

        var publicKey = WireGuardKeys.PublicKeyFromPrivate(privateKey);

        Assert.Equal(FromHex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"), publicKey);
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-base64")]
    [InlineData("AAAA")]
    public void PublicKeyFromPrivate_rejects_bad_keys(string key)
    {
        Assert.Throws<ArgumentException>(() => WireGuardKeys.PublicKeyFromPrivate(key));
    }

    private static string FromHex(string hex) => Convert.ToBase64String(Convert.FromHexString(hex));
}
