using Kiberkit.Core.Admin;

namespace Kiberkit.Admin.Android;

public sealed class AndroidAdminTokenStore : IAdminTokenStore
{
    private static string Key(string serverId) => "admin_token_" + serverId;

    public async Task<string> GetAsync(string serverId)
    {
        try
        {
            return await SecureStorage.Default.GetAsync(Key(serverId)) ?? string.Empty;
        }
        catch (Exception)
        {
            return string.Empty;
        }
    }

    public async Task SetAsync(string serverId, string token)
    {
        try
        {
            await SecureStorage.Default.SetAsync(Key(serverId), token);
        }
        catch (Exception ex)
        {
            throw new AdminControlException("не удалось сохранить токен в защищённом хранилище: " + ex.Message, inner: ex);
        }
    }

    public Task RemoveAsync(string serverId)
    {
        try
        {
            SecureStorage.Default.Remove(Key(serverId));
        }
        catch (Exception)
        {
        }
        return Task.CompletedTask;
    }
}

public static class AndroidAdminBootstrap
{
    public static async Task EnsureAsync(string registryPath, AndroidAdminTokenStore tokens)
    {
        if (File.Exists(registryPath)) return;

        var url = Preferences.Default.Get("admin_server", "https://kiberkit.duckdns.org");
        var token = string.Empty;
        try
        {
            token = await SecureStorage.Default.GetAsync("admin_token") ?? string.Empty;
        }
        catch (Exception)
        {
        }
        if (string.IsNullOrWhiteSpace(token))
            token = Preferences.Default.Get("admin_token_fallback", string.Empty);

        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) uri = new Uri("https://kiberkit.duckdns.org");
        var profile = ServerProfile.Normalize(new ServerProfile
        {
            Id = "default",
            Name = "Основной сервер",
            Host = uri.Host,
            ControlUrl = url,
            SshUser = "root",
        });
        var store = new ServerRegistryStore(registryPath);
        store.Save(new ServersDocument { ActiveServerId = profile.Id, Servers = [profile] });

        if (!string.IsNullOrWhiteSpace(token))
        {
            await tokens.SetAsync(profile.Id, token);
            try { SecureStorage.Default.Remove("admin_token"); } catch (Exception) { }
            Preferences.Default.Remove("admin_token_fallback");
        }
        Preferences.Default.Remove("admin_server");
    }
}
