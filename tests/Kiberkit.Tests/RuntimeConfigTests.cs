using Kiberkit.Core.Runtime;

namespace Kiberkit.Tests;

public sealed class RuntimeConfigTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "kk-runtime-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    private const string Profile = """
        mixed-port: 7890
        allow-lan: true
        mode: rule
        log-level: warning
        tun:
          enable: true
          stack: gvisor
        dns:
          enable: true
          listen: 127.0.0.1:1053
          nameserver:
            - https://1.1.1.1/dns-query
        proxies:
          - name: VPS
            type: wireguard
            private-key: __KK_LOCAL_KEY__
        rules:
          - MATCH,VPS
        """;

    [Fact]
    public void Build_rewrites_ports_and_controller()
    {
        var result = RuntimeConfig.Build(Profile, 7891, 1054, 9091, "s3cret", "KEY=");

        Assert.Contains("mixed-port: 7891", result.Yaml);
        Assert.Contains("external-controller: 127.0.0.1:9091", result.Yaml);
        Assert.Contains("secret: s3cret", result.Yaml);
        Assert.Contains("bind-address: 127.0.0.1", result.Yaml);
        Assert.Contains("listen: 127.0.0.1:1054", result.Yaml);
        Assert.Contains("private-key: KEY=", result.Yaml);
        Assert.True(result.DnsListenFound);

        Assert.DoesNotContain("mixed-port: 7890", result.Yaml);
        Assert.DoesNotContain("__KK_LOCAL_KEY__", result.Yaml);
        Assert.DoesNotContain("log-level: warning", result.Yaml);
        Assert.DoesNotContain("allow-lan: true", result.Yaml);
    }

    [Fact]
    public void Build_injects_provider_direct_rule_after_rules_key()
    {
        var result = RuntimeConfig.Build(Profile, 7890, 1053, 9090, "s", "K");

        var rulesIndex = result.Yaml.IndexOf("rules:", StringComparison.Ordinal);
        var safetyIndex = result.Yaml.IndexOf("kiberkit.duckdns.org,DIRECT", StringComparison.Ordinal);

        Assert.True(rulesIndex >= 0);
        Assert.True(safetyIndex > rulesIndex, "safety rule must follow the rules: key");
    }

    [Fact]
    public void Build_removes_tun_block_but_keeps_next_section()
    {
        var result = RuntimeConfig.Build(Profile, 7890, 1053, 9090, "s", "K");

        Assert.Contains("tun:", result.Yaml);
        Assert.Contains("enable: false", result.Yaml);
        Assert.DoesNotContain("stack: gvisor", result.Yaml);
        Assert.Contains("dns:", result.Yaml);
    }

    [Fact]
    public void Build_requires_key_for_placeholder()
    {
        Assert.Throws<InvalidOperationException>(() => RuntimeConfig.Build(Profile, 7890, 1053, 9090, "s"));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(70000)]
    public void Build_rejects_bad_ports(int port)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => RuntimeConfig.Build("a: b", port, 1053, 9090, "s"));
    }

    [Fact]
    public void Build_reports_missing_dns_listen()
    {
        var result = RuntimeConfig.Build("dns:\n  enable: true\nrules: []\n", 7890, 1053, 9090, "s");

        Assert.False(result.DnsListenFound);
    }

    [Fact]
    public void SecretStore_is_stable_and_hex()
    {
        var path = Path.Combine(_dir, "data", "secret.txt");
        var store = new SecretStore(path);

        var first = store.GetOrCreate();
        var second = store.GetOrCreate();

        Assert.Equal(first, second);
        Assert.Equal(32, first.Length);
        Assert.Matches("^[0-9a-f]{32}$", first);
        Assert.Equal(first, File.ReadAllText(path));
    }
}
