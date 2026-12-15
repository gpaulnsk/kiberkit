using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Kiberkit.Core.Json;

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
