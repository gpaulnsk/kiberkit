using System.Security.Cryptography;
using System.Text;

namespace Kiberkit.Core.Runtime;

/// <summary>Stores the mihomo external-controller secret in data/secret.txt.</summary>
public sealed class SecretStore
{
    public string FilePath { get; }

    public SecretStore(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) throw new ArgumentException("file path is required", nameof(filePath));
        FilePath = filePath;
    }

    public string GetOrCreate()
    {
        if (File.Exists(FilePath))
        {
            try
            {
                var existing = File.ReadLines(FilePath).FirstOrDefault()?.Trim();
                if (!string.IsNullOrEmpty(existing)) return existing;
            }
            catch (IOException)
            {
            }
        }

        var directory = Path.GetDirectoryName(FilePath);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        var secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
        File.WriteAllText(FilePath, secret, Encoding.ASCII);
        return secret;
    }
}
