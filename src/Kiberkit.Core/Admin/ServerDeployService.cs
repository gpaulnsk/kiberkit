namespace Kiberkit.Core.Admin;

public sealed class ServerConnectionInfo
{
    public bool Reachable { get; set; }
    public string Hostname { get; set; } = string.Empty;
    public string Python { get; set; } = string.Empty;
    public string Docker { get; set; } = string.Empty;
    public string Caddy { get; set; } = string.Empty;
    public string ControlActive { get; set; } = string.Empty;
    public string Version { get; set; } = string.Empty;
    public bool HasConfig { get; set; }
    public string Error { get; set; } = string.Empty;
}

public sealed record ServerDeployResult(int ExitCode, string Output);

public interface IServerDeployment
{
    Task<ServerConnectionInfo> TestConnectionAsync(CancellationToken ct = default);
    Task<ServerDeployResult> DeployAsync(string zipPath, string publicUrl, bool update, CancellationToken ct = default);
}

/// <summary>
/// Installs and updates Kiberkit Server over SSH/SCP using the system OpenSSH client.
/// </summary>
public sealed class ServerDeployService : IServerDeployment
{
    private readonly ICommandRunner _runner;
    private readonly ServerProfile _profile;

    public ServerDeployService(ICommandRunner runner, ServerProfile profile)
    {
        _runner = runner ?? throw new ArgumentNullException(nameof(runner));
        _profile = ServerProfile.Normalize(profile);
    }

    public async Task<ServerConnectionInfo> TestConnectionAsync(CancellationToken ct = default)
    {
        var dir = EscapeSingle(_profile.RemoteDir);
        var remote =
            "printf 'HOST=%s\\n' \"$(hostname 2>/dev/null || true)\"; " +
            "printf 'PYTHON=%s\\n' \"$(python3 -V 2>&1 || true)\"; " +
            "printf 'DOCKER=%s\\n' \"$(docker --version 2>&1 || true)\"; " +
            "printf 'CADDY=%s\\n' \"$(caddy version 2>&1 | head -1 || true)\"; " +
            "printf 'CONTROL=%s\\n' \"$(systemctl is-active kit-control 2>/dev/null || true)\"; " +
            $"printf 'CONFIG=%s\\n' \"$(test -f '{dir}/config.json' && echo yes || echo no)\"; " +
            $"printf 'VERSION=%s\\n' \"$(cat '{dir}/VERSION' 2>/dev/null || true)\"";
        var result = await _runner.RunAsync("ssh", SshArguments(remote), ct).ConfigureAwait(false);
        var info = new ServerConnectionInfo();
        if (result.ExitCode != 0)
        {
            info.Error = string.IsNullOrWhiteSpace(result.StandardError) ? result.StandardOutput.Trim() : result.StandardError.Trim();
            return info;
        }
        info.Reachable = true;
        foreach (var raw in result.StandardOutput.Split('\n'))
        {
            var line = raw.Trim();
            if (line.StartsWith("HOST=", StringComparison.Ordinal)) info.Hostname = line[5..];
            else if (line.StartsWith("PYTHON=", StringComparison.Ordinal)) info.Python = line[7..];
            else if (line.StartsWith("DOCKER=", StringComparison.Ordinal)) info.Docker = line[7..];
            else if (line.StartsWith("CADDY=", StringComparison.Ordinal)) info.Caddy = line[6..];
            else if (line.StartsWith("CONTROL=", StringComparison.Ordinal)) info.ControlActive = line[8..];
            else if (line.StartsWith("CONFIG=", StringComparison.Ordinal)) info.HasConfig = line[7..].Equals("yes", StringComparison.OrdinalIgnoreCase);
            else if (line.StartsWith("VERSION=", StringComparison.Ordinal)) info.Version = line[8..];
        }
        return info;
    }

    public async Task<ServerDeployResult> DeployAsync(string zipPath, string publicUrl, bool update, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(zipPath) || !File.Exists(zipPath))
            throw new AdminControlException("server package zip not found");
        if (!string.IsNullOrWhiteSpace(publicUrl) &&
            (!Uri.TryCreate(publicUrl, UriKind.Absolute, out var uri) ||
             (uri.Scheme != Uri.UriSchemeHttps && uri.Scheme != Uri.UriSchemeHttp)))
            throw new ArgumentException("publicUrl must be an absolute http(s) URL", nameof(publicUrl));

        var remoteZip = "/tmp/kiberkit-server-deploy.zip";
        var scp = await _runner.RunAsync("scp", ScpArguments(zipPath, remoteZip), ct).ConfigureAwait(false);
        if (scp.ExitCode != 0)
        {
            var err = string.IsNullOrWhiteSpace(scp.StandardError) ? scp.StandardOutput.Trim() : scp.StandardError.Trim();
            throw new AdminControlException("scp upload failed: " + err, scp.ExitCode, err);
        }

        var quotedUrl = EscapeSingle(publicUrl ?? string.Empty);
        var dir = EscapeSingle(_profile.RemoteDir);
        var host = EscapeSingle(_profile.Host);
        var mode = update ? "update" : "install";
        var remote =
            "set -e; " +
            "if ! command -v python3 >/dev/null 2>&1; then (apt-get update >/dev/null 2>&1; apt-get install -y python3 >/dev/null 2>&1) || true; fi; " +
            "rm -rf /tmp/kiberkit-server-deploy; mkdir -p /tmp/kiberkit-server-deploy; " +
            "python3 -c \"import zipfile; zipfile.ZipFile('/tmp/kiberkit-server-deploy.zip').extractall('/tmp/kiberkit-server-deploy')\"; " +
            "sed -i 's/\\r$//' /tmp/kiberkit-server-deploy/*.sh /tmp/kiberkit-server-deploy/*.py /tmp/kiberkit-server-deploy/amnezia/*.sh /tmp/kiberkit-server-deploy/amnezia/Dockerfile 2>/dev/null || true; " +
            "cd /tmp/kiberkit-server-deploy; " +
            $"KK_DIR='{dir}' KK_ENDPOINT_HOST='{host}' KK_PUBLIC_URL='{quotedUrl}' sh deploy_vps.sh {mode}; " +
            "rm -f /tmp/kiberkit-server-deploy.zip";
        var result = await _runner.RunAsync("ssh", SshArguments(remote), ct).ConfigureAwait(false);
        var output = string.Join("\n", new[] { result.StandardOutput.Trim(), result.StandardError.Trim() }.Where(s => s.Length > 0));
        if (result.ExitCode != 0)
            throw new AdminControlException("server deploy failed: " + (output.Length > 0 ? output : "exit " + result.ExitCode), result.ExitCode, output);
        return new ServerDeployResult(result.ExitCode, output);
    }

    private List<string> SshArguments(string remoteCommand)
    {
        var args = new List<string>
        {
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=10",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=2",
        };
        if (_profile.SshPort != 22)
        {
            args.Add("-p");
            args.Add(_profile.SshPort.ToString());
        }
        if (!string.IsNullOrWhiteSpace(_profile.SshKeyPath))
        {
            args.Add("-i");
            args.Add(_profile.SshKeyPath);
        }
        args.Add(_profile.SshUser + "@" + _profile.Host);
        args.Add(remoteCommand);
        return args;
    }

    private List<string> ScpArguments(string localPath, string remotePath)
    {
        var args = new List<string>
        {
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=10",
        };
        if (_profile.SshPort != 22)
        {
            args.Add("-P");
            args.Add(_profile.SshPort.ToString());
        }
        if (!string.IsNullOrWhiteSpace(_profile.SshKeyPath))
        {
            args.Add("-i");
            args.Add(_profile.SshKeyPath);
        }
        args.Add(localPath);
        args.Add(_profile.SshUser + "@" + _profile.Host + ":" + remotePath);
        return args;
    }

    private static string EscapeSingle(string value) => value.Replace("'", "'\\''");
}
