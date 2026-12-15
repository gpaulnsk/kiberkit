namespace Kiberkit.Admin.Android;

public static class AdminSession
{
    public const string DefaultServer = "https://kiberkit.duckdns.org";

    public static string ServerUrl
    {
        get => Preferences.Default.Get("admin_server", DefaultServer);
        set => Preferences.Default.Set("admin_server", value);
    }

    public static async Task<string> LoadTokenAsync()
    {
        try
        {
            var secure = await SecureStorage.Default.GetAsync("admin_token");
            if (!string.IsNullOrWhiteSpace(secure)) return secure;
        }
        catch (Exception)
        {
        }
        return Preferences.Default.Get("admin_token_fallback", string.Empty);
    }

    public static async Task SaveAsync(string server, string token)
    {
        ServerUrl = server;
        try
        {
            await SecureStorage.Default.SetAsync("admin_token", token);
            Preferences.Default.Remove("admin_token_fallback");
        }
        catch (Exception)
        {
            Preferences.Default.Set("admin_token_fallback", token);
        }
    }
}
