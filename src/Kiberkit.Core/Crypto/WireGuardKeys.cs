using System.Security.Cryptography;
using Org.BouncyCastle.Crypto.Parameters;

namespace Kiberkit.Core.Crypto;

/// <summary>WireGuard X25519 key generation and public-key derivation.</summary>
public static class WireGuardKeys
{
    public static (string PrivateKey, string PublicKey) Generate()
    {
        var seed = RandomNumberGenerator.GetBytes(32);
        Clamp(seed);

        var privateKey = new X25519PrivateKeyParameters(seed, 0);
        var publicKey = privateKey.GeneratePublicKey().GetEncoded();
        return (Convert.ToBase64String(seed), Convert.ToBase64String(publicKey));
    }

    public static string PublicKeyFromPrivate(string privateKey)
    {
        var bytes = Parse(privateKey, nameof(privateKey));
        var parameters = new X25519PrivateKeyParameters(bytes, 0);
        return Convert.ToBase64String(parameters.GeneratePublicKey().GetEncoded());
    }

    public static bool IsValid(string? key)
    {
        if (string.IsNullOrWhiteSpace(key)) return false;
        try
        {
            return Convert.FromBase64String(key.Trim()).Length == 32;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    private static byte[] Parse(string key, string name)
    {
        if (!IsValid(key)) throw new ArgumentException("WireGuard key must be base64 of 32 bytes", name);
        return Convert.FromBase64String(key.Trim());
    }

    private static void Clamp(byte[] key)
    {
        key[0] &= 248;
        key[31] &= 127;
        key[31] |= 64;
    }
}
