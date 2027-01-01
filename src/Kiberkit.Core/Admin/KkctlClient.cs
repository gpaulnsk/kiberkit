using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Kiberkit.Core.Json;

namespace Kiberkit.Core.Admin;

/// <summary>
/// Talks to the VPS over SSH and runs the local admin CLI
/// (/opt/kiberkit-control/kkctl.py), mirroring admin/bin/admin-lib.ps1.
/// </summary>
public sealed partial class KkctlClient : IAdminServerClient
{
    private readonly ICommandRunner _runner;
    private readonly AdminSettings _settings;

    public KkctlClient(ICommandRunner runner, AdminSettings settings)
    {
        _runner = runner ?? throw new ArgumentNullException(nameof(runner));
        _settings = AdminSettings.Normalize(settings);
    }

    private string RemoteCli => $"python3 {_settings.RemoteDir}/kkctl.py";

    public Task<AdminServerStatus> GetStatusAsync(CancellationToken ct = default) =>
        CallAsync<AdminServerStatus>("status", ct);

    public async Task<IReadOnlyList<AdminRequestItem>> GetRequestsAsync(CancellationToken ct = default)
    {
        var response = await CallAsync<AdminRequestsResponse>("requests", ct).ConfigureAwait(false);
        return response.Requests;
    }

    public async Task<IReadOnlyList<AdminClientItem>> GetClientsAsync(CancellationToken ct = default)
    {
        var response = await CallAsync<AdminClientsResponse>("clients", ct).ConfigureAwait(false);
        return response.Clients;
    }

    public async Task<IReadOnlyList<AdminReportItem>> GetReportsAsync(CancellationToken ct = default)
    {
        var response = await CallAsync<AdminReportsResponse>("reports", ct).ConfigureAwait(false);
        return response.Reports;
    }

    public Task<AdminReportResult> SendReportAsync(string url, AdminReportProbes? probes = null, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(url)) throw new ArgumentException("url is required", nameof(url));
        var encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(url.Trim()));
        if (probes is null) return CallAsync<AdminReportResult>($"report {encoded}", ct);
        var probeJson = JsonSerializer.Serialize(probes, KkJson.Options);
        var encodedProbes = Convert.ToBase64String(Encoding.UTF8.GetBytes(probeJson));
        return CallAsync<AdminReportResult>($"report {encoded} {encodedProbes}", ct);
    }

    public Task<ControlActionResult> ApproveAsync(string id, int? slot = null, CancellationToken ct = default)
    {
        RequireId(id);
        return CallAsync<ControlActionResult>(slot is null ? $"approve {id}" : $"approve {id} {slot}", ct);
    }

    public Task<ControlActionResult> RejectAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return CallAsync<ControlActionResult>($"reject {id}", ct);
    }

    public Task<ControlActionResult> ReprofileAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return CallAsync<ControlActionResult>($"reprofile {id}", ct);
    }

    public Task<ControlActionResult> RevokeClientAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return CallAsync<ControlActionResult>($"revoke {id}", ct);
    }

    public Task<ClientExport> ExportClientAsync(string id, CancellationToken ct = default)
    {
        RequireId(id);
        return CallAsync<ClientExport>($"export {id}", ct);
    }

    public Task<ClientImportResult> ImportClientAsync(ClientImportRequest request, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(request);
        var json = JsonSerializer.Serialize(request, KkJson.Options);
        var encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(json));
        return CallAsync<ClientImportResult>($"import {encoded}", ct);
    }

    public Task<AdminServerStatus> RotateTlsAsync(CancellationToken ct = default) =>
        CallAsync<AdminServerStatus>("tls-rotate", ct);

    public Task<AdminServerStatus> SetAutoApproveAsync(bool enabled, CancellationToken ct = default) =>
        CallAsync<AdminServerStatus>(enabled ? "auto-approve on" : "auto-approve off", ct);

    public async Task<ServerStatus> GetServerStatusAsync(CancellationToken ct = default)
    {
        const string remote =
            "echo HOST=$(hostname); " +
            "echo CONT=$(docker ps --format \"{{.Names}}={{.Status}}\" | grep amnezia-wg || true); " +
            "echo PEERS=$(docker exec amnezia-wg awg show wg0 2>/dev/null | grep -c \"^peer:\" || true); " +
            "echo AWG=$(docker exec amnezia-wg awg --version 2>&1 | head -1); " +
            "echo GO=$(docker exec amnezia-wg amneziawg-go --version 2>&1 | head -1)";

        var result = await RunAsync(remote, ct).ConfigureAwait(false);
        var status = new ServerStatus { Host = _settings.VpsHost };
        if (result.ExitCode != 0)
        {
            status.Error = result.StandardError.Trim();
            return status;
        }

        foreach (var raw in result.StandardOutput.Split('\n'))
        {
            var line = raw.Trim();
            if (line.StartsWith("HOST=", StringComparison.Ordinal)) { status.Hostname = line[5..]; status.Reachable = status.Hostname.Length > 0; }
            else if (line.StartsWith("CONT=", StringComparison.Ordinal)) status.Container = line[5..];
            else if (line.StartsWith("PEERS=", StringComparison.Ordinal)) status.Peers = line[6..];
            else if (line.StartsWith("AWG=", StringComparison.Ordinal)) status.Awg = line[4..];
            else if (line.StartsWith("GO=", StringComparison.Ordinal)) status.Go = line[3..];
        }

        return status;
    }

    private async Task<T> CallAsync<T>(string cliArguments, CancellationToken ct)
    {
        var result = await RunAsync($"{RemoteCli} {cliArguments}", ct).ConfigureAwait(false);
        if (result.ExitCode != 0)
        {
            var error = string.IsNullOrWhiteSpace(result.StandardError) ? result.StandardOutput.Trim() : result.StandardError.Trim();
            throw new AdminControlException($"kkctl {cliArguments.Split(' ')[0]} failed: {error}", result.ExitCode, error);
        }

        var text = result.StandardOutput.Trim();
        if (text.Length == 0) throw new AdminControlException("empty control response", result.ExitCode);

        try
        {
            return JsonSerializer.Deserialize<T>(text, KkJson.Options)
                ?? throw new AdminControlException("empty control response", result.ExitCode);
        }
        catch (JsonException ex)
        {
            throw new AdminControlException("invalid control response: " + Truncate(text, 200), result.ExitCode, text, ex);
        }
    }

    private Task<CommandResult> RunAsync(string remoteCommand, CancellationToken ct)
    {
        var arguments = new List<string>
        {
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=8",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=2",
        };
        if (_settings.SshPort != 22)
        {
            arguments.Add("-p");
            arguments.Add(_settings.SshPort.ToString());
        }
        if (!string.IsNullOrWhiteSpace(_settings.SshKeyPath))
        {
            arguments.Add("-i");
            arguments.Add(_settings.SshKeyPath);
        }
        arguments.Add(_settings.SshUser + "@" + _settings.VpsHost);
        arguments.Add(remoteCommand);
        return _runner.RunAsync("ssh", arguments, ct);
    }

    private static void RequireId(string id)
    {
        if (string.IsNullOrWhiteSpace(id) || !ValidIdRegex().IsMatch(id))
            throw new ArgumentException("invalid control id", nameof(id));
    }

    [GeneratedRegex("^[A-Za-z0-9_]+$")]
    private static partial Regex ValidIdRegex();

    private static string Truncate(string value, int length) => value.Length <= length ? value : value[..length];
}
