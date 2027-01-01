using System.Text;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Enrollment;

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

    [Fact]
    public async Task SendReport_passes_probes_and_reads_route()
    {
        var runner = new FakeRunner
        {
            Result = new CommandResult(0, """{"ok":true,"route":"VPS","rule":"DOMAIN-SUFFIX,example.com,ChatGPT-Швеция","rule_status":"added","result":"VPS · HTTP 200"}""", ""),
        };
        var client = new KkctlClient(runner, new AdminSettings());

        var result = await client.SendReportAsync("https://example.com/", new AdminReportProbes
        {
            Direct = new ProbeResult { Http = 0, Time = 1.0, Error = "TaskCanceledException" },
            Proxy = new ProbeResult { Http = 200, Time = 0.2 },
            Warp = new ProbeResult { Http = 200, Time = 0.3 },
        });

        var command = runner.Arguments[^1];
        Assert.StartsWith("python3 /opt/kiberkit-control/kkctl.py report ", command);
        var parts = command.Split(' ');
        Assert.Equal(5, parts.Length);
        var probesJson = Encoding.UTF8.GetString(Convert.FromBase64String(parts[4]));
        Assert.Contains("\"direct\"", probesJson);
        Assert.Contains("\"warp\"", probesJson);
        Assert.Equal("VPS", result.Route);
        Assert.Equal("added", result.RuleStatus);
    }

    [Theory]
    [InlineData("https://www.example.com/path", "example.com")]
    [InlineData("http://Example.com:8080/", "example.com")]
    public void ResourceRuleApplier_extracts_domain(string url, string expected)
    {
        Assert.Equal(expected, ResourceRuleApplier.ExtractDomain(url));
    }

    [Fact]
    public void ResourceRuleApplier_builds_route_rules()
    {
        Assert.Equal("DOMAIN-SUFFIX,example.com,DIRECT", ResourceRuleApplier.BuildRule("example.com", "DIRECT"));
        Assert.Equal("DOMAIN-SUFFIX,example.com,ChatGPT-Швеция", ResourceRuleApplier.BuildRule("example.com", "VPS"));
        Assert.Equal("DOMAIN-SUFFIX,example.com,WARP", ResourceRuleApplier.BuildRule("example.com", "WARP"));
        Assert.Equal("IP-CIDR,192.0.2.10/32,ChatGPT-Швеция,no-resolve", ResourceRuleApplier.BuildRule("192.0.2.10", "VPS"));
    }

    [Fact]
    public void ResourceRuleApplier_upserts_rule_after_anchor_and_updates_existing()
    {
        const string yaml = "rules:\n  - DOMAIN-SUFFIX,opencode.ai,ChatGPT-Швеция\n  - DOMAIN-SUFFIX,models.dev,ChatGPT-Швеция\n  - MATCH,WARP\n";
        const string rule = "DOMAIN-SUFFIX,example.com,DIRECT";

        var added = ResourceRuleApplier.UpsertRule(yaml, rule);
        Assert.Equal("added", added.Status);
        var lines = added.Text.Split('\n');
        Assert.Equal("  - DOMAIN-SUFFIX,example.com,DIRECT", lines[3]);

        var again = ResourceRuleApplier.UpsertRule(added.Text, rule);
        Assert.Equal("exists", again.Status);

        var updated = ResourceRuleApplier.UpsertRule(added.Text, "DOMAIN-SUFFIX,example.com,WARP");
        Assert.Equal("updated", updated.Status);
        Assert.Contains("- DOMAIN-SUFFIX,example.com,WARP", updated.Text);
        Assert.DoesNotContain("- DOMAIN-SUFFIX,example.com,DIRECT", updated.Text);
    }

    [Fact]
    public void ResourceRuleApplier_upsert_preserves_crlf_and_bom()
    {
        const string yaml = "\uFEFFrules:\r\n  - DOMAIN-SUFFIX,models.dev,ChatGPT-Швеция\r\n  - MATCH,WARP\r\n";
        var result = ResourceRuleApplier.UpsertRule(yaml, "DOMAIN-SUFFIX,example.com,WARP");

        Assert.Equal("added", result.Status);
        Assert.StartsWith("\uFEFF", result.Text);
        Assert.Contains("\r\n  - DOMAIN-SUFFIX,example.com,WARP\r\n", result.Text);
        Assert.DoesNotContain("\n", result.Text.Replace("\r\n", ""));
    }

    [Fact]
    public async Task ResourceRuleApplier_updates_repo_and_live_files()
    {
        var repo = Path.Combine(_dir, "repo");
        var live = Path.Combine(_dir, "live");
        Directory.CreateDirectory(Path.Combine(repo, "rules"));
        Directory.CreateDirectory(Path.Combine(repo, "server"));
        Directory.CreateDirectory(Path.Combine(live, "configs", "client1", "profiles"));
        Directory.CreateDirectory(Path.Combine(live, "data"));

        const string yaml = "rules:\n  - DOMAIN-SUFFIX,models.dev,ChatGPT-Швеция\n  - MATCH,WARP\n";
        File.WriteAllText(Path.Combine(repo, "rules", "base.yaml"), yaml);
        File.WriteAllText(Path.Combine(repo, "server", "profile.full.template.yaml"), yaml);
        File.WriteAllText(Path.Combine(live, "configs", "client1", "profiles", "client1.yaml"), yaml);
        File.WriteAllText(Path.Combine(live, "data", "runtime.yaml"), "mixed-port: 7890\n" + yaml);
        File.WriteAllText(Path.Combine(live, "settings.json"), """{"profile":"client1","apiPort":9090}""");

        var result = await new ResourceRuleApplier().ApplyAsync(
            "https://www.example.org/page", "VPS", new AdminSettings(), repo, live);

        Assert.Equal("example.org", result.Domain);
        Assert.Equal("DOMAIN-SUFFIX,example.org,ChatGPT-Швеция", result.Rule);
        Assert.Equal(4, result.Changed.Count);
        Assert.False(result.Reloaded);
        foreach (var path in new[]
                 {
                     Path.Combine(repo, "rules", "base.yaml"),
                     Path.Combine(repo, "server", "profile.full.template.yaml"),
                     Path.Combine(live, "configs", "client1", "profiles", "client1.yaml"),
                     Path.Combine(live, "data", "runtime.yaml"),
                 })
        {
            Assert.Contains(result.Rule, File.ReadAllText(path, Encoding.UTF8));
        }

        var second = await new ResourceRuleApplier().ApplyAsync(
            "https://example.org", "VPS", new AdminSettings(), repo, live);
        Assert.Empty(second.Changed);
        Assert.Equal(4, second.Unchanged.Count);
    }

    [Fact]
    public void AdminApiClient_rejects_plain_http_for_remote_host()
    {
        using var http = new HttpClient(new StubHttpHandler(_ => new HttpResponseMessage(System.Net.HttpStatusCode.OK)));
        Assert.Throws<ArgumentException>(() => new AdminApiClient(http, "http://example.test", "token"));
        var loopback = new AdminApiClient(http, "http://127.0.0.1:8098", "token");
        Assert.NotNull(loopback);
    }

    [Fact]
    public async Task AdminApiClient_gets_status_with_token()
    {
        var handler = new StubHttpHandler(_ => new HttpResponseMessage(System.Net.HttpStatusCode.OK)
        {
            Content = new StringContent("""{"ok":true,"hostname":"vps","container":"amnezia-wg=Up","peers":"25","auto_approve":true,"auto_approve_until":"2026-12-15T23:59:59+07:00"}""", Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);
        var client = new AdminApiClient(http, "https://example.test", "secret-token");

        var status = await client.GetStatusAsync();

        Assert.Equal("vps", status.Hostname);
        Assert.Equal("25", status.Peers);
        Assert.True(status.AutoApprove);
        Assert.Equal(HttpMethod.Get, handler.Request!.Method);
        Assert.Equal("/api/v2/admin/status", handler.Request.RequestUri!.AbsolutePath);
        Assert.Equal("secret-token", handler.Request.Headers.GetValues("X-Admin-Token").Single());
    }

    [Fact]
    public async Task AdminApiClient_approves_and_surfaces_error()
    {
        var calls = 0;
        var handler = new StubHttpHandler(_ =>
        {
            calls++;
            return calls == 1
                ? new HttpResponseMessage(System.Net.HttpStatusCode.OK)
                {
                    Content = new StringContent("""{"status":"approved","client_id":"client_1","ip":"10.8.2.10","slot":10}""", Encoding.UTF8, "application/json"),
                }
                : new HttpResponseMessage(System.Net.HttpStatusCode.Unauthorized)
                {
                    Content = new StringContent("""{"error":"admin token required"}""", Encoding.UTF8, "application/json"),
                };
        });
        using var http = new HttpClient(handler);
        var client = new AdminApiClient(http, "https://example.test", "bad");

        var result = await client.ApproveAsync("req_1");
        Assert.Equal("approved", result.Status);
        Assert.Equal(10, result.Slot);
        Assert.Equal("/api/v2/admin/requests/req_1/approve", handler.LastRequest!.RequestUri!.AbsolutePath);
        Assert.Equal("{}", handler.LastBody);

        var ex = await Assert.ThrowsAsync<AdminControlException>(() => client.ApproveAsync("req_2"));
        Assert.Equal(401, ex.ExitCode);
        Assert.Contains("admin token required", ex.Message);
    }

    [Fact]
    public async Task AdminApiClient_sets_auto_approve()
    {
        var handler = new StubHttpHandler(request => new HttpResponseMessage(System.Net.HttpStatusCode.OK)
        {
            Content = new StringContent("""{"ok":true,"auto_approve":true,"auto_approve_until":""}""", Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);
        var client = new AdminApiClient(http, "https://example.test", "secret-token");

        var status = await client.SetAutoApproveAsync(true);

        Assert.True(status.AutoApprove);
        Assert.Equal(HttpMethod.Post, handler.Request!.Method);
        Assert.Equal("/api/v2/admin/auto-approve", handler.Request.RequestUri!.AbsolutePath);
        Assert.Equal("""{"enabled":true}""", handler.LastBody);
    }

    [Fact]
    public async Task KkctlClient_sets_auto_approve()
    {
        var runner = new FakeRunner
        {
            Result = new CommandResult(0, """{"ok":true,"auto_approve":true}""", ""),
        };
        var client = new KkctlClient(runner, new AdminSettings());

        var status = await client.SetAutoApproveAsync(true);

        Assert.True(status.AutoApprove);
        Assert.Equal("python3 /opt/kiberkit-control/kkctl.py auto-approve on", runner.Arguments[^1]);
    }

    [Fact]
    public async Task AdminMainViewModel_auto_approve_disables_other_servers()
    {
        var registryPath = Path.Combine(_dir, "admin-auto", "servers.json");
        var store = new ServerRegistryStore(registryPath);
        var s1 = ServerProfile.Normalize(new ServerProfile { Id = "s1", Name = "Первый", Host = "192.0.2.5", ControlUrl = "https://s1.test" });
        var s2 = ServerProfile.Normalize(new ServerProfile { Id = "s2", Name = "Второй", Host = "192.0.2.6", ControlUrl = "https://s2.test" });
        store.Save(new ServersDocument { ActiveServerId = "s2", Servers = [s1, s2] });
        var f1 = new FakeServerClient { Status = new AdminServerStatus { Ok = true, AutoApprove = true } };
        var f2 = new FakeServerClient { Status = new AdminServerStatus { Ok = true, AutoApprove = false } };
        var vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = store,
            AdminVersion = "1.0.0",
            ClientFactory = profile => Task.FromResult<IAdminServerClient>(profile.Id == "s1" ? f1 : f2),
            ConfirmAsync = _ => Task.FromResult(true),
        });
        await vm.RefreshAsync();
        Assert.False(vm.AutoApproveActive);
        vm.IsWriteEnabled = true;

        vm.AutoApproveCommand.Execute(null);

        for (var i = 0; i < 100 && (f2.AutoApproveCalls.Count == 0 || vm.IsBusy); i++) await Task.Delay(20);
        await Task.Delay(50);

        Assert.Equal(new[] { false }, f1.AutoApproveCalls);
        Assert.Equal(new[] { true }, f2.AutoApproveCalls);
        Assert.False(f1.Status.AutoApprove);
        Assert.True(f2.Status.AutoApprove);
        Assert.True(vm.AutoApproveActive);
    }

    [Fact]
    public void AdminModels_classify_status_colors_and_server_colors()
    {
        var pending = new AdminRequestItem { Id = "r1", Status = "pending" };
        var approved = new AdminRequestItem { Id = "r2", Status = "approved" };
        var expired = new AdminRequestItem { Id = "r3", Status = "expired" };
        var revoked = new AdminClientItem { Id = "c1", Status = "revoked" };
        var active = new AdminClientItem { Id = "c2", Status = "active" };

        Assert.Equal("pending", pending.StatusKind);
        Assert.Equal("approved", approved.StatusKind);
        Assert.Equal("closed", expired.StatusKind);
        Assert.Equal("closed", revoked.StatusKind);
        Assert.Equal("active", active.StatusKind);

        var colorA = ServerColorPalette.For("s1", "Первый");
        var colorB = ServerColorPalette.For("s2", "Второй");
        Assert.StartsWith("#", colorA);
        Assert.StartsWith("#", colorB);
        Assert.Equal(colorA, ServerColorPalette.For("s1", "Другое имя"));
        var item = new AdminRequestItem { Status = "pending", ServerId = "s1", ServerName = "Первый" };
        Assert.Equal(colorA, item.ServerColor);
    }

    [Fact]
    public void ServerRegistryStore_migrates_legacy_settings_and_persists()
    {
        var path = Path.Combine(_dir, "servers.json");
        var store = new ServerRegistryStore(path);
        var doc = store.Load(new AdminSettings { VpsHost = "192.0.2.5", SshUser = "admin" });

        Assert.Single(doc.Servers);
        Assert.Equal("192.0.2.5", doc.Servers[0].Host);
        Assert.Equal("admin", doc.Servers[0].SshUser);
        Assert.Equal(doc.Servers[0].Id, doc.ActiveServerId);

        doc.Servers.Add(ServerProfile.Normalize(new ServerProfile { Id = "second", Name = "Второй", Host = "192.0.2.6" }));
        doc.ActiveServerId = "second";
        store.Save(doc);

        var reloaded = new ServerRegistryStore(path).Load();
        Assert.Equal(2, reloaded.Servers.Count);
        Assert.Equal("second", reloaded.ActiveServerId);
    }

    [Fact]
    public async Task ServerDeployService_parses_connection_info()
    {
        var runner = new SequenceRunner
        {
            Results =
            [
                new CommandResult(0, "HOST=vps2\nPYTHON=Python 3.12.3\nDOCKER=Docker 27\nCADDY=v2.10\nCONTROL=active\nCONFIG=yes\nVERSION=0.6.0\n", "")
            ],
        };
        var deploy = new ServerDeployService(runner, new ServerProfile { Host = "192.0.2.5", SshUser = "root", SshPort = 2222, SshKeyPath = @"C:\keys\id" });
        var info = await deploy.TestConnectionAsync();

        Assert.True(info.Reachable);
        Assert.Equal("vps2", info.Hostname);
        Assert.Equal("active", info.ControlActive);
        Assert.True(info.HasConfig);
        Assert.Equal("0.6.0", info.Version);
        Assert.Equal("ssh", runner.Calls[0].FileName);
        Assert.Contains("-p", runner.Calls[0].Arguments);
        Assert.Contains("2222", runner.Calls[0].Arguments);
        Assert.Contains("-i", runner.Calls[0].Arguments);
    }

    [Fact]
    public async Task AdminMainViewModel_moves_client_between_servers()
    {
        var registryPath = Path.Combine(_dir, "admin", "servers.json");
        var store = new ServerRegistryStore(registryPath);
        var s1 = ServerProfile.Normalize(new ServerProfile { Id = "s1", Name = "Первый", Host = "192.0.2.5", ControlUrl = "https://s1.test" });
        var s2 = ServerProfile.Normalize(new ServerProfile { Id = "s2", Name = "Второй", Host = "192.0.2.6", ControlUrl = "https://s2.test" });
        store.Save(new ServersDocument { ActiveServerId = "s1", Servers = [s1, s2] });

        var source = new FakeServerClient
        {
            Clients = [new AdminClientItem { Id = "c1", Name = "client-x", Slot = 23, Ip = "10.8.2.23", Status = "active" }],
            Export = new ClientExport { ClientId = "c1", RequestId = "r1", Name = "client-x", MachineId = "PC1", PublicKey = "pk", Slot = 23, Ip = "10.8.2.23" },
        };
        var target = new FakeServerClient
        {
            ImportResult = new ClientImportResult { Status = "approved", ClientId = "c2", RequestId = "r2", Slot = 25, Ip = "10.8.2.25", Profile = "profile-yaml", DeviceToken = "dtok", ControlUrl = "https://s2.test" },
        };
        var vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = store,
            AdminVersion = "1.0.0",
            ClientFactory = profile => Task.FromResult<IAdminServerClient>(profile.Id == "s1" ? source : target),
            ConfirmAsync = _ => Task.FromResult(true),
        });
        vm.IsWriteEnabled = true;
        vm.SelectedClient = vm.Clients.FirstOrDefault() ?? source.Clients[0];
        vm.MoveTargetServer = s2;

        await vm.MoveClientAsync();

        Assert.True(source.Revoked);
        Assert.NotNull(target.Imported);
        Assert.Equal("client-x", target.Imported!.Name);
        Assert.Equal("PC1", target.Imported.MachineId);
        Assert.Equal("pk", target.Imported.PublicKey);
        Assert.Contains("слот 25", vm.LastMoveSummary);
        Assert.True(File.Exists(vm.LastMovePackagePath));
        Assert.Contains("profile-yaml", File.ReadAllText(vm.LastMovePackagePath));
    }

    [Fact]
    public async Task AdminMainViewModel_aggregates_clients_requests_reports_across_servers()
    {
        var registryPath = Path.Combine(_dir, "admin-agg", "servers.json");
        var store = new ServerRegistryStore(registryPath);
        var s1 = ServerProfile.Normalize(new ServerProfile { Id = "s1", Name = "Первый", Host = "192.0.2.5", ControlUrl = "https://s1.test" });
        var s2 = ServerProfile.Normalize(new ServerProfile { Id = "s2", Name = "Второй", Host = "192.0.2.6", ControlUrl = "https://s2.test" });
        store.Save(new ServersDocument { ActiveServerId = "s1", Servers = [s1, s2] });

        var f1 = new FakeServerClient
        {
            Clients = [new AdminClientItem { Id = "c1", Name = "client-1", Status = "active", Slot = 10 }],
            Requests = [new AdminRequestItem { Id = "r1", Name = "req-1", Status = "pending", Created = "2026-01-01T00:00:00Z" }],
            Reports = [new AdminReportItem { Id = 1, Created = "2026-01-01T00:00:00Z", ClientId = "c1" }],
        };
        var f2 = new FakeServerClient
        {
            Clients = [new AdminClientItem { Id = "c2", Name = "client-2", Status = "active", Slot = 11 }],
            Requests = [new AdminRequestItem { Id = "r2", Name = "req-2", Status = "pending", Created = "2026-01-02T00:00:00Z" }],
            Reports = [new AdminReportItem { Id = 2, Created = "2026-01-02T00:00:00Z", ClientId = "c2" }],
        };
        var vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = store,
            AdminVersion = "1.0.0",
            ClientFactory = profile => Task.FromResult<IAdminServerClient>(profile.Id == "s1" ? f1 : f2),
            ConfirmAsync = _ => Task.FromResult(true),
        });

        await vm.RefreshAsync();

        Assert.Equal(2, vm.ServerTabs.Count);
        Assert.True(vm.ServerTabs[0].IsSelected);
        Assert.False(vm.ServerTabs[1].IsSelected);
        Assert.Equal(2, vm.ServersForTransfer.Count);
        Assert.Equal(2, vm.Clients.Count);
        Assert.Equal("Первый", vm.Clients.First(c => c.Id == "c1").ServerName);
        Assert.Equal("Второй", vm.Clients.First(c => c.Id == "c2").ServerName);
        Assert.Equal("s1", vm.Clients.First(c => c.Id == "c1").ServerId);
        Assert.Equal(2, vm.Requests.Count);
        Assert.Equal("Первый", vm.Requests.First(r => r.Id == "r1").ServerName);
        Assert.Equal("Второй", vm.Requests.First(r => r.Id == "r2").ServerName);
        Assert.Equal("r2", vm.Requests[0].Id);
        Assert.Equal(2, vm.Reports.Count);
        Assert.Equal("Первый", vm.Reports.First(r => r.Client == "c1").ServerName);
        Assert.Equal("Второй", vm.Reports.First(r => r.Client == "c2").ServerName);
    }

    [Fact]
    public async Task AdminMainViewModel_adds_draft_server_tab_and_saves_it()
    {
        var registryPath = Path.Combine(_dir, "admin-tabs", "servers.json");
        var store = new ServerRegistryStore(registryPath);
        var s1 = ServerProfile.Normalize(new ServerProfile { Id = "s1", Name = "Первый", Host = "192.0.2.5", ControlUrl = "https://s1.test" });
        store.Save(new ServersDocument { ActiveServerId = "s1", Servers = [s1] });
        var fake = new FakeServerClient();
        var vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = store,
            AdminVersion = "1.0.0",
            ClientFactory = _ => Task.FromResult<IAdminServerClient>(fake),
            ConfirmAsync = _ => Task.FromResult(true),
        });

        vm.AddServerCommand.Execute(null);

        Assert.Equal(2, vm.Servers.Count);
        Assert.Equal(2, vm.ServerTabs.Count);
        Assert.NotNull(vm.SelectedServer);
        Assert.True(vm.SelectedServer!.IsDraft);
        Assert.Equal("Новый сервер", vm.EditName);
        Assert.Equal("Новый сервер", vm.ServerTabs[1].Name);

        vm.IsWriteEnabled = true;
        vm.EditName = "Третий";
        vm.EditHost = "192.0.2.7";
        vm.EditSshUser = "root";
        vm.EditSshPort = "22";
        vm.EditRemoteDir = "/opt/kiberkit-control";
        vm.EditControlUrl = "https://s3.test";
        vm.UpdateServerCommand.Execute(null);
        await Task.Delay(50);

        Assert.False(vm.SelectedServer!.IsDraft);
        Assert.Equal("Третий", vm.SelectedServer.Name);
        var saved = store.Load();
        Assert.Equal(2, saved.Servers.Count);
        Assert.Contains(saved.Servers, s => s.Name == "Третий" && s.Host == "192.0.2.7");

        vm.SelectServerCommand.Execute(vm.ServerTabs[0]);
        await Task.Delay(20);
        Assert.Equal("Первый", vm.SelectedServer!.Name);
        Assert.True(vm.ServerTabs[0].IsSelected);
        Assert.False(vm.ServerTabs[1].IsSelected);
    }

    private sealed class SequenceRunner : ICommandRunner
    {
        public List<CommandResult> Results { get; init; } = [];
        public List<(string FileName, List<string> Arguments)> Calls { get; } = [];
        private int _index;

        public Task<CommandResult> RunAsync(string fileName, IReadOnlyList<string> arguments, CancellationToken ct = default)
        {
            Calls.Add((fileName, arguments.ToList()));
            var result = Results[Math.Min(_index++, Results.Count - 1)];
            return Task.FromResult(result);
        }
    }

    [Fact]
    public async Task Refresh_applies_tls_status_and_builds_join_qr_and_link()
    {
        var path = Path.Combine(_dir, "servers.json");
        var store = new ServerRegistryStore(path);
        var s1 = ServerProfile.Normalize(new ServerProfile { Id = "s1", Name = "Delta", Host = "192.0.2.10", ControlUrl = "https://old.test" });
        store.Save(new ServersDocument { ActiveServerId = "s1", Servers = [s1] });
        const string pin = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
        var fake = new FakeServerClient
        {
            Status = new AdminServerStatus
            {
                Ok = true,
                PublicUrl = "https://192.0.2.10:8444",
                Tls = new AdminTlsStatus
                {
                    Managed = true,
                    Current = new AdminTlsCurrentInfo { Id = "2", Url = "https://192.0.2.10:8444", CertPin = pin, Current = true },
                    Generations =
                    [
                        new AdminTlsGeneration { Id = "2", Url = "https://192.0.2.10:8444", CertPin = pin, Current = true, Clients = 1 },
                        new AdminTlsGeneration { Id = "1", Url = "https://192.0.2.10:8443", CertPin = new string('e', 64), Clients = 2 },
                    ],
                },
            },
        };
        var vm = new AdminMainViewModel(new AdminViewModelOptions
        {
            RegistryStore = store,
            AdminVersion = "1.0.0",
            ClientFactory = _ => Task.FromResult<IAdminServerClient>(fake),
            ConfirmAsync = _ => Task.FromResult(true),
        });

        await vm.RefreshAsync();

        Assert.NotNull(vm.SelectedServer);
        Assert.Equal("https://192.0.2.10:8444", vm.SelectedServer!.ControlUrl);
        Assert.Equal(pin, vm.SelectedServer.TlsPin);
        Assert.StartsWith("https://kiberkit.duckdns.org/join/", vm.JoinUrl);
        Assert.DoesNotContain(" ", vm.JoinUrl);
        Assert.StartsWith("kiberkit://enroll?server=", vm.JoinWindowsLink);
        Assert.Contains(pin, vm.JoinWindowsLink);
        Assert.NotNull(vm.JoinQrPng);
        Assert.True(vm.JoinQrPng!.Length > 100);
        Assert.Contains("поколение 2", vm.TlsStatusText);
        Assert.Contains("клиентов 2", vm.TlsStatusText);
        var reloaded = store.Load();
        Assert.Equal(pin, reloaded.Servers.Single().TlsPin);
    }

    private sealed class FakeServerClient : IAdminServerClient
    {
        public AdminServerStatus Status { get; set; } = new() { Ok = true };
        public List<AdminClientItem> Clients { get; init; } = [];
        public List<AdminRequestItem> Requests { get; init; } = [];
        public List<AdminReportItem> Reports { get; init; } = [];
        public ClientExport Export { get; init; } = new();
        public ClientImportResult ImportResult { get; init; } = new();
        public ClientImportRequest? Imported { get; private set; }
        public bool Revoked { get; private set; }

        public Task<AdminServerStatus> GetStatusAsync(CancellationToken ct = default) => Task.FromResult(Status);
        public Task<IReadOnlyList<AdminRequestItem>> GetRequestsAsync(CancellationToken ct = default) => Task.FromResult<IReadOnlyList<AdminRequestItem>>(Requests);
        public Task<IReadOnlyList<AdminClientItem>> GetClientsAsync(CancellationToken ct = default) => Task.FromResult<IReadOnlyList<AdminClientItem>>(Clients);
        public Task<IReadOnlyList<AdminReportItem>> GetReportsAsync(CancellationToken ct = default) => Task.FromResult<IReadOnlyList<AdminReportItem>>(Reports);
        public Task<AdminReportResult> SendReportAsync(string url, AdminReportProbes? probes = null, CancellationToken ct = default) => Task.FromResult(new AdminReportResult { Ok = true });
        public Task<ControlActionResult> ApproveAsync(string id, int? slot = null, CancellationToken ct = default) => Task.FromResult(new ControlActionResult { Status = "approved", Slot = slot });
        public Task<ControlActionResult> RejectAsync(string id, CancellationToken ct = default) => Task.FromResult(new ControlActionResult { Status = "rejected" });
        public Task<ControlActionResult> ReprofileAsync(string id, CancellationToken ct = default) => Task.FromResult(new ControlActionResult());
        public Task<ControlActionResult> RevokeClientAsync(string id, CancellationToken ct = default) { Revoked = true; return Task.FromResult(new ControlActionResult { Status = "revoked" }); }
        public Task<ClientExport> ExportClientAsync(string id, CancellationToken ct = default) => Task.FromResult(Export);
        public Task<ClientImportResult> ImportClientAsync(ClientImportRequest request, CancellationToken ct = default) { Imported = request; return Task.FromResult(ImportResult); }
        public Task<AdminServerStatus> RotateTlsAsync(CancellationToken ct = default) => Task.FromResult(new AdminServerStatus { Ok = true });
        public List<bool> AutoApproveCalls { get; } = [];
        public Task<AdminServerStatus> SetAutoApproveAsync(bool enabled, CancellationToken ct = default)
        {
            AutoApproveCalls.Add(enabled);
            Status = new AdminServerStatus
            {
                Ok = Status.Ok,
                Hostname = Status.Hostname,
                Container = Status.Container,
                Peers = Status.Peers,
                Awg = Status.Awg,
                Go = Status.Go,
                Version = Status.Version,
                ProfileRules = Status.ProfileRules,
                PublicUrl = Status.PublicUrl,
                Tls = Status.Tls,
                AutoApprove = enabled,
                AutoApproveUntil = "",
            };
            return Task.FromResult(Status);
        }
    }

    private sealed class StubHttpHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        public HttpRequestMessage? Request { get; private set; }
        public HttpRequestMessage? LastRequest => Request;
        public string? LastBody { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Request = request;
            LastBody = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
            return responder(request);
        }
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
