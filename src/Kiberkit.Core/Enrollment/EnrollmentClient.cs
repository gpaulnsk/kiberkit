using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Kiberkit.Core.Json;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Enrollment;

/// <summary>Client for the Kiberkit control plane API v2 (enrollment subset).</summary>
public sealed class EnrollmentClient
{
    public const string DefaultBaseUrl = "https://kiberkit.duckdns.org/";

    private readonly HttpClient _http;
    private readonly Uri _baseUri;

    public EnrollmentClient(HttpClient http, Uri? baseUri = null)
    {
        _http = http ?? throw new ArgumentNullException(nameof(http));
        var uri = baseUri ?? new Uri(DefaultBaseUrl);
        _baseUri = uri.AbsoluteUri.EndsWith('/') ? uri : new Uri(uri.AbsoluteUri + "/");
    }

    public Uri BaseUri => _baseUri;

    /// <summary>Creates a client whose transport trusts only the given server certificate pin.</summary>
    public static EnrollmentClient CreatePinned(Uri baseUri, string? certPin)
    {
        ArgumentNullException.ThrowIfNull(baseUri);
        return new EnrollmentClient(PinnedHttp.CreateClient(certPin), baseUri);
    }

    /// <summary>Creates an enrollment request; the server answers 201 with a pending token.</summary>
    public async Task<EnrollmentResponse> RequestAsync(EnrollmentRequest request, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (string.IsNullOrWhiteSpace(request.Name)) throw new ArgumentException("name is required", nameof(request));
        if (string.IsNullOrWhiteSpace(request.PublicKey)) throw new ArgumentException("public key is required", nameof(request));

        using var message = new HttpRequestMessage(HttpMethod.Post, new Uri(_baseUri, "api/v2/request"))
        {
            Content = JsonBody(request),
        };
        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "enrollment request failed");

        var parsed = JsonSerializer.Deserialize<EnrollmentResponse>(body, KkJson.Options)
            ?? throw new EnrollmentException("empty enrollment response", response.StatusCode);
        if (string.IsNullOrWhiteSpace(parsed.RequestId) || string.IsNullOrWhiteSpace(parsed.PendingToken))
            throw new EnrollmentException("enrollment response is missing request_id/pending_token", response.StatusCode);
        return parsed;
    }

    /// <summary>Polls the request status; an approved answer carries the profile and device token.</summary>
    public async Task<EnrollmentStatus> GetStatusAsync(EnrollmentState state, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(state);
        if (string.IsNullOrWhiteSpace(state.RequestId) || string.IsNullOrWhiteSpace(state.PendingToken))
            throw new ArgumentException("request_id and pending_token are required", nameof(state));

        var path = "api/v2/request/" + Uri.EscapeDataString(state.RequestId);
        using var message = new HttpRequestMessage(HttpMethod.Get, new Uri(_baseUri, path));
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", state.PendingToken);

        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "enrollment status failed");

        return JsonSerializer.Deserialize<EnrollmentStatus>(body, KkJson.Options)
            ?? throw new EnrollmentException("empty enrollment status", response.StatusCode);
    }

    /// <summary>Reports client state with the device token (POST /api/v2/state).</summary>
    public Task SendStateAsync(string deviceToken, ClientState state, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(state);
        return PostAuthorizedAsync("api/v2/state", deviceToken, state, "state report failed", ct);
    }

    /// <summary>Reads the public server info (current TLS generation URL/pin).</summary>
    public async Task<ServerInfoResponse> GetInfoAsync(CancellationToken ct = default)
    {
        using var response = await _http.GetAsync(new Uri(_baseUri, "api/v2/info"), ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "server info failed");
        return JsonSerializer.Deserialize<ServerInfoResponse>(body, KkJson.Options)
            ?? throw new EnrollmentException("empty server info", response.StatusCode);
    }

    /// <summary>Reports the client's current TLS generation and receives the current server URL/pin.</summary>
    public async Task<CheckinResponse> CheckinAsync(string deviceToken, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(deviceToken)) throw new ArgumentException("device token is required", nameof(deviceToken));
        using var message = new HttpRequestMessage(HttpMethod.Post, new Uri(_baseUri, "api/v2/client/checkin"))
        {
            Content = JsonBody(new { }),
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", deviceToken);
        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "checkin failed");
        if (string.IsNullOrWhiteSpace(body)) return new CheckinResponse { Ok = true };
        return JsonSerializer.Deserialize<CheckinResponse>(body, KkJson.Options) ?? new CheckinResponse { Ok = true };
    }

    /// <summary>Checks whether the server has a newer profile for this active device.</summary>
    public async Task<ClientProfileResponse> GetProfileUpdateAsync(
        string deviceToken,
        string? currentSha256 = null,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(deviceToken)) throw new ArgumentException("device token is required", nameof(deviceToken));
        using var message = new HttpRequestMessage(HttpMethod.Post, new Uri(_baseUri, "api/v2/client/profile"))
        {
            Content = JsonBody(new ClientProfileRequest { ProfileSha256 = (currentSha256 ?? string.Empty).Trim() }),
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", deviceToken);
        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "profile update check failed");
        if (string.IsNullOrWhiteSpace(body)) throw new EnrollmentException("empty profile update response", response.StatusCode);
        return JsonSerializer.Deserialize<ClientProfileResponse>(body, KkJson.Options)
            ?? throw new EnrollmentException("empty profile update response", response.StatusCode);
    }

    /// <summary>Sends a diagnostics payload with the device token (POST /api/v2/report).</summary>
    public async Task<ReportResponse> SendReportAsync(string deviceToken, DiagnosticReport report, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(report);
        if (string.IsNullOrWhiteSpace(deviceToken)) throw new ArgumentException("device token is required", nameof(deviceToken));

        using var message = new HttpRequestMessage(HttpMethod.Post, new Uri(_baseUri, "api/v2/report"))
        {
            Content = JsonBody(report),
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", deviceToken);

        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, "diagnostic report failed");
        if (string.IsNullOrWhiteSpace(body)) return new ReportResponse { Ok = true };
        try
        {
            return JsonSerializer.Deserialize<ReportResponse>(body, KkJson.Options) ?? new ReportResponse { Ok = true };
        }
        catch (JsonException)
        {
            return new ReportResponse { Ok = true };
        }
    }

    private async Task PostAuthorizedAsync<T>(string path, string deviceToken, T payload, string errorMessage, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(deviceToken)) throw new ArgumentException("device token is required", nameof(deviceToken));

        using var message = new HttpRequestMessage(HttpMethod.Post, new Uri(_baseUri, path))
        {
            Content = JsonBody(payload),
        };
        message.Headers.Authorization = new AuthenticationHeaderValue("Bearer", deviceToken);

        using var response = await _http.SendAsync(message, ct).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw Error(response, body, errorMessage);
    }

    private static StringContent JsonBody<T>(T value) =>
        new(JsonSerializer.Serialize(value, KkJson.Options), Encoding.UTF8, "application/json");

    private static EnrollmentException Error(HttpResponseMessage response, string body, string message)
    {
        string? serverError = null;
        try
        {
            using var document = JsonDocument.Parse(body);
            if (document.RootElement.TryGetProperty("error", out var element)) serverError = element.GetString();
        }
        catch (JsonException)
        {
        }

        var text = serverError is null
            ? $"{message}: HTTP {(int)response.StatusCode}"
            : $"{message}: HTTP {(int)response.StatusCode} ({serverError})";
        return new EnrollmentException(text, response.StatusCode, serverError);
    }
}
