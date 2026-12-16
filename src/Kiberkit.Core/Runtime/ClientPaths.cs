namespace Kiberkit.Core.Runtime;

/// <summary>Resolves the client data directory and migrates the legacy folder once.</summary>
public static class ClientPaths
{
    public const string EnvRoot = "KK_CLIENT_ROOT";
    private const string LegacyFolder = "Mini";
    private const string ClientFolder = "Client";

    public static string ResolveAppDataRoot()
    {
        var baseDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Kiberkit");
        var target = Path.Combine(baseDir, ClientFolder);
        var legacy = Path.Combine(baseDir, LegacyFolder);
        try
        {
            if (!Directory.Exists(target) && Directory.Exists(legacy)) Directory.Move(legacy, target);
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
        if (Directory.Exists(target) || !Directory.Exists(legacy)) return target;
        return legacy;
    }

    public static string RootFromEnvironment(string? overrideRoot = null)
    {
        if (!string.IsNullOrWhiteSpace(overrideRoot)) return overrideRoot;
        var custom = Environment.GetEnvironmentVariable(EnvRoot);
        return string.IsNullOrWhiteSpace(custom) ? ResolveAppDataRoot() : custom;
    }
}
