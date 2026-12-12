using Kiberkit.Core.Admin;

namespace Kiberkit.Tests;

public sealed class AdminTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "kk-admin-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    [Fact]
    public void SettingsStore_uses_defaults_and_merges_partial_json()
    {
        var path = Path.Combine(_dir, "settings.json");
        var store = new AdminSettingsStore(path);

        var defaults = store.Load();
        Assert.Equal("46.226.165.226", defaults.VpsHost);
        Assert.Equal("root", defaults.SshUser);
        Assert.Equal(7890, defaults.ProxyPort);

        Directory.CreateDirectory(_dir);
        File.WriteAllText(path, """{"vpsHost":"192.0.2.5","proxyPort":0}""");
        var merged = store.Load();

        Assert.Equal("192.0.2.5", merged.VpsHost);
        Assert.Equal("root", merged.SshUser);
        Assert.Equal(7890, merged.ProxyPort);
    }

    [Fact]
    public void SettingsStore_saves_camel_case()
    {
        var path = Path.Combine(_dir, "settings.json");
        new AdminSettingsStore(path).Save(new AdminSettings { VpsHost = "192.0.2.5", ProxyPort = 7891 });

        var text = File.ReadAllText(path);
        Assert.Contains("\"vpsHost\":\"192.0.2.5\"", text);
        Assert.Contains("\"proxyPort\":7891", text);
    }

    [Fact]
    public async Task GetRequests_runs_kkctl_over_ssh_and_parses()
    {
        var runner = new FakeRunner
        {
            Result = new CommandResult(0, """{"requests":[{"id":"req_1","name":"client7","status":"pending","slot":null}]}""", ""),
        };
        var client = new KkctlClient(runner, new AdminSettings());

        var requests = await client.GetRequestsAsync();

        Assert.Single(requests);
        Assert.Equal("req_1", requests[0].Id);
        Assert.Null(requests[0].Slot);
        Assert.Equal("ssh", runner.FileName);
        Assert.Contains("root@46.226.165.226", runner.Arguments);
        Assert.Equal("python3 /opt/kiberkit-control/kkctl.py requests", runner.Arguments[^1]);
    }

    [Fact]
    public async Task Approve_passes_optional_slot()
    {
        var runner = new FakeRunner
        {
            Result = new CommandResult(0, """{"status":"approved","client_id":"client_1","ip":"10.8.2.9","slot":9}""", ""),
        };
        var client = new KkctlClient(runner, new AdminSettings());

        var result = await client.ApproveAsync("req_1", 9);

        Assert.Equal("approved", result.Status);
        Assert.Equal(9, result.Slot);
        Assert.Equal("python3 /opt/kiberkit-control/kkctl.py approve req_1 9", runner.Arguments[^1]);
    }

    [Fact]
    public async Task Control_failure_surfaces_stderr()
    {
        var runner = new FakeRunner { Result = new CommandResult(255, "", "ssh: connect to host failed") };
        var client = new KkctlClient(runner, new AdminSettings());

        var exception = await Assert.ThrowsAsync<AdminControlException>(() => client.GetClientsAsync());

        Assert.Equal(255, exception.ExitCode);
        Assert.Contains("ssh: connect to host failed", exception.Message);
    }

    [Theory]
    [InlineData("bad id")]
    [InlineData("")]
    [InlineData("req;rm")]
    public async Task Invalid_id_is_rejected(string id)
    {
        var client = new KkctlClient(new FakeRunner(), new AdminSettings());

        await Assert.ThrowsAsync<ArgumentException>(() => client.RejectAsync(id));
    }

    [Fact]
    public async Task Server_status_parses_probe_lines()
    {
        const string output =
            "HOST=vps-kiberkit\n" +
            "CONT=amnezia-wg=Up 2 hours\n" +
            "PEERS=22\n" +
            "AWG=amneziawg-tools v3.1\n" +
            "GO=amneziawg-go v0.0.20250522\n";
        var runner = new FakeRunner { Result = new CommandResult(0, output, "") };
        var client = new KkctlClient(runner, new AdminSettings { VpsHost = "192.0.2.10" });

        var status = await client.GetServerStatusAsync();

        Assert.True(status.Reachable);
        Assert.Equal("vps-kiberkit", status.Hostname);
        Assert.Equal("amnezia-wg=Up 2 hours", status.Container);
        Assert.Equal("22", status.Peers);
        Assert.Equal("192.0.2.10", status.Host);
    }

    [Fact]
    public async Task Server_status_reports_unreachable()
    {
        var runner = new FakeRunner { Result = new CommandResult(255, "", "timeout") };
        var client = new KkctlClient(runner, new AdminSettings());

        var status = await client.GetServerStatusAsync();

        Assert.False(status.Reachable);
        Assert.Equal("timeout", status.Error);
    }

    private sealed class FakeRunner : ICommandRunner
    {
        public CommandResult Result { get; set; } = new(0, "{}", "");
        public string FileName { get; private set; } = string.Empty;
        public List<string> Arguments { get; } = [];

        public Task<CommandResult> RunAsync(string fileName, IReadOnlyList<string> arguments, CancellationToken ct = default)
        {
            FileName = fileName;
            Arguments.Clear();
            Arguments.AddRange(arguments);
            return Task.FromResult(Result);
        }
    }
}
