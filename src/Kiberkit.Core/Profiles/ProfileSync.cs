using System.Security.Cryptography;
using System.Text;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Profiles;

public sealed record ProfileSyncResult(bool Changed, bool Updated, string ProfileSha256, string YamlPath, string? BackupPath);

/// <summary>
/// Downloads a newer server-issued profile for an active device and applies it
/// atomically. Device token and connection settings stay untouched.
/// </summary>
public static class ProfileSync
{
    public static string ComputeSha256(string profileText)
    {
        ArgumentNullException.ThrowIfNull(profileText);
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(profileText))).ToLowerInvariant();
    }

    public static async Task<ProfileSyncResult> CheckAndApplyAsync(
        string root,
        string profileName,
        string yamlPath,
        string deviceToken,
        string? envOverride = null,
        Func<Uri, string, EnrollmentClient>? clientFactory = null,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("root is required", nameof(root));
        if (string.IsNullOrWhiteSpace(profileName)) throw new ArgumentException("profile name is required", nameof(profileName));
        if (string.IsNullOrWhiteSpace(yamlPath)) throw new ArgumentException("profile path is required", nameof(yamlPath));
        if (string.IsNullOrWhiteSpace(deviceToken)) throw new ArgumentException("device token is required", nameof(deviceToken));
        if (!File.Exists(yamlPath)) throw new FileNotFoundException("profile not found", yamlPath);

        var localText = Encoding.UTF8.GetString(await File.ReadAllBytesAsync(yamlPath, ct).ConfigureAwait(false));
        var localSha = ComputeSha256(localText);
        var connection = ClientControlUrl.Resolve(envOverride, root, profileName);
        clientFactory ??= EnrollmentClient.CreatePinned;
        var client = clientFactory(connection.BaseUri, connection.Pin);
        var response = await client.GetProfileUpdateAsync(deviceToken, localSha, ct).ConfigureAwait(false);
        var expected = (response.ProfileSha256 ?? string.Empty).Trim().ToLowerInvariant();
        if (!response.Changed)
            return new ProfileSyncResult(false, false, expected.Length == 64 ? expected : localSha, yamlPath, null);

        var profile = response.Profile;
        if (string.IsNullOrWhiteSpace(profile))
            throw new EnrollmentException("server reported a changed profile without body");
        if (!IsSha256(expected))
            throw new EnrollmentException("server returned an invalid profile sha256");
        var actual = ComputeSha256(profile);
        if (!string.Equals(actual, expected, StringComparison.Ordinal))
            throw new EnrollmentException("downloaded profile sha256 mismatch");
        if (string.Equals(actual, localSha, StringComparison.Ordinal))
            return new ProfileSyncResult(false, false, actual, yamlPath, null);
        if (!profile.Contains("proxies:", StringComparison.Ordinal) || !profile.Contains("rules:", StringComparison.Ordinal))
            throw new EnrollmentException("downloaded profile is not a Kiberkit profile");

        var backupPath = yamlPath + ".bak";
        var tempPath = yamlPath + ".new";
        try
        {
            File.Copy(yamlPath, backupPath, overwrite: true);
            await File.WriteAllBytesAsync(tempPath, new UTF8Encoding(false).GetBytes(profile), ct).ConfigureAwait(false);
            var written = await File.ReadAllBytesAsync(tempPath, ct).ConfigureAwait(false);
            var writtenSha = Convert.ToHexString(SHA256.HashData(written)).ToLowerInvariant();
            if (!string.Equals(writtenSha, expected, StringComparison.Ordinal))
                throw new IOException("profile verification failed after write");
            File.Move(tempPath, yamlPath, overwrite: true);
        }
        catch
        {
            try
            {
                if (File.Exists(tempPath)) File.Delete(tempPath);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
            throw;
        }

        return new ProfileSyncResult(true, true, actual, yamlPath, backupPath);
    }

    private static bool IsSha256(string value) =>
        value.Length == 64 && value.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f');
}
