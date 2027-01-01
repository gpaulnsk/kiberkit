using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Kiberkit.Core.Json;
// HTTPS-only admin API client (loopback HTTP allowed for local tests).

namespace Kiberkit.Core.Admin;

/// <summary>
/// HTTPS client for the Kiberkit Server admin API (/api/v2/admin/*).
/// Used by the Android admin app; the admin token is sent in X-Admin-Token.
/// </summary>
public sealed class AdminApiClient : IAdminServerClient
{
    private readonly HttpClient _http;
    private readonly Uri _baseUri;
    private string _token;

    public AdminApiClient(HttpClient http, string baseUrl, string adminToken)
    {
        _http = http ?? throw new ArgumentNullException(nameof(http));
        if (string.IsNullOrWhiteSpace(baseUrl)) throw new ArgumentException("server url is required", nameof(baseUrl));
        var normalized = baseUrl.Trim().TrimEnd('/') + "/";
        if (!Uri.TryCreate(normalized, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttps && uri.Scheme != Uri.UriSchemeHttp))
            throw new ArgumentException("absolute http(s) server url is required", nameof(baseUrl));
        if (uri.Scheme == Uri.UriSchemeHttp && uri.Host is not ("127.0.0.1" or "localhost" or "::1"))
            throw new ArgumentException("admin server url must use https (or loopback)", nameof(baseUrl));
        _baseUri = uri;
        _token = adminToken?.Trim() ?? string.Empty;
    }

    public void SetToken(string token) => _token = token?.Trim() ?? string.Empty;

    public Task<AdminServerStatus> GetStatusAsync(CancellationToken ct = default) =>
        SendAsync<AdminServerStatus>(HttpMethod.Get, "api/v2/admin/status", null, ct);

    public async Task<IReadOnlyList<AdminRequestItem>> GetRequestsAsync(CancellationToken ct = default) =>
        (await SendAsync<AdminRequestsResponse>(HttpMethod.Get, "api/v2/admin/requests", null, ct).ConfigureAwait(false)).Requests;

    public async Task<IReadOnlyList<AdminClientItem>> GetClientsAsync(CancellationToken ct = default) =>
        (await SendAsync<AdminClientsResponse>(HttpMethod.Get, "api/v2/admin/clients", null, ct).ConfigureAwait(false)).Clients;

    public async Task<IReadOnlyList<AdminReportItem>> GetReportsAsync(CancellationToken ct = default) =>
        (await SendAsync<AdminReportsResponse>(HttpMethod.Get, "api/v2/admin/reports", null, ct).ConfigureAwait(false)).Reports;

    public Task<ControlActionResult> ApproveAsync(string id, int? slot = null, CancellationToken ct = default)
    {
        RequireId(id);
        object body = slot is int value ? new { slot = value } : new { };
        return SendAsync<ControlActionResult>(HttpMethod.Post, $"api/v2/admin/requests/{id}/approve", body, ct);
    }

    public Task<ControlActionResult> RejectAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return SendAsync<ControlActionResult>(HttpMethod.Post, $"api/v2/admin/requests/{id}/reject", new { }, ct);
    }

    public Task<ControlActionResult> ReprofileAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return SendAsync<ControlActionResult>(HttpMethod.Post, $"api/v2/admin/requests/{id}/reprofile", new { }, ct);
    }

    public Task<ControlActionResult> RevokeClientAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return SendAsync<ControlActionResult>(HttpMethod.Post, $"api/v2/admin/clients/{id}/revoke", new { }, ct);
    }

    public Task<AdminReportResult> SendReportAsync(string url, AdminReportProbes? probes = null, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(url)) throw new ArgumentException("url is required", nameof(url));
        return SendAsync<AdminReportResult>(HttpMethod.Post, "api/v2/admin/report",
            new { url = url.Trim(), client_version = "admin-android", probes }, ct);
    }

    public Task<ClientExport> ExportClientAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return SendAsync<ClientExport>(HttpMethod.Get, $"api/v2/admin/clients/{id}/export", null, ct);
    }

    public Task<ClientImportResult> ImportClientAsync(ClientImportRequest request, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(request);
        return SendAsync<ClientImportResult>(HttpMethod.Post, "api/v2/admin/clients/import", request, ct);
    }

    public Task<AdminServerStatus> RotateTlsAsync(CancellationToken ct = default) =>
        SendAsync<AdminServerStatus>(HttpMethod.Post, "api/v2/admin/tls/rotate", new { }, ct);

    public Task<AdminServerStatus> SetAutoApproveAsync(bool enabled, CancellationToken ct = default) =>
        SendAsync<AdminServerStatus>(HttpMethod.Post, "api/v2/admin/auto-approve", new { enabled }, ct);

    private async Task<T> SendAsync<T>(HttpMethod method, string path, object? body, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(method, new Uri(_baseUri, path));
        if (!string.IsNullOrEmpty(_token)) request.Headers.TryAddWithoutValidation("X-Admin-Token", _token);
        if (body is not null)
            request.Content = new StringContent(JsonSerializer.Serialize(body, KkJson.Options), Encoding.UTF8, "application/json");

        using var response = await _http.SendAsync(request, ct).ConfigureAwait(false);
        var text = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode)
        {
            string? serverError = null;
            try
            {
                using var doc = JsonDocument.Parse(text);
                if (doc.RootElement.TryGetProperty("error", out var element)) serverError = element.GetString();
            }
            catch (JsonException)
            {
            }
            var message = serverError is null
                ? $"HTTP {(int)response.StatusCode}"
                : $"HTTP {(int)response.StatusCode}: {serverError}";
            throw new AdminControlException(message, (int)response.StatusCode, text);
        }

        if (string.IsNullOrWhiteSpace(text))
            return Activator.CreateInstance<T>();
        try
        {
            return JsonSerializer.Deserialize<T>(text, KkJson.Options)
                   ?? throw new AdminControlException("empty control response");
        }
        catch (JsonException ex)
        {
            throw new AdminControlException("invalid control response", null, text, ex);
        }
    }

    private static void RequireId(string id)
    {
        if (string.IsNullOrWhiteSpace(id) || !Regex.IsMatch(id, "^[A-Za-z0-9_]+$"))
            throw new ArgumentException("invalid control id", nameof(id));
    }
}
