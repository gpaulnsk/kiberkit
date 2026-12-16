using Kiberkit.Core.Admin;

namespace Kiberkit.Tests;

public sealed class ResourceRuleApplierTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "kk-rules-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, true);
    }

    private static string Profile(string rule) =>
        "rules:\n  - DOMAIN-SUFFIX,models.dev,VPS\n  - " + rule + "\n  - RULE-SET,ru,DIRECT\n";

    [Fact]
    public async Task Concurrent_apply_keeps_all_rules_and_leaves_no_temp_files()
    {
        var repo = Path.Combine(_dir, "repo");
        var live = Path.Combine(_dir, "live");
        Directory.CreateDirectory(Path.Combine(repo, "rules"));
        Directory.CreateDirectory(Path.Combine(repo, "server"));
        Directory.CreateDirectory(Path.Combine(live, "data"));
        var initial = Profile("DOMAIN-SUFFIX,example.org,DIRECT");
        File.WriteAllText(Path.Combine(repo, "rules", "base.yaml"), initial);
        File.WriteAllText(Path.Combine(repo, "server", "profile.full.template.yaml"), initial);
        File.WriteAllText(Path.Combine(live, "data", "runtime.yaml"), initial);

        var applier = new ResourceRuleApplier();
        var settings = new AdminSettings();
        var urls = new[] { "https://a.example/", "https://b.example/", "https://c.example/", "https://d.example/" };
        var results = await Task.WhenAll(urls.Select(url =>
            applier.ApplyAsync(url, "DIRECT", settings, repo, live)));

        var baseRuleFile = Path.Combine(repo, "rules", "base.yaml");
        Assert.All(results, result => Assert.Contains(result.Changed, item => item.StartsWith(baseRuleFile)));
        foreach (var path in new[]
        {
            baseRuleFile,
            Path.Combine(repo, "server", "profile.full.template.yaml"),
            Path.Combine(live, "data", "runtime.yaml"),
        })
        {
            var text = File.ReadAllText(path);
            foreach (var host in new[] { "a.example", "b.example", "c.example", "d.example" })
                Assert.Contains("DOMAIN-SUFFIX," + host + ",DIRECT", text);
            Assert.DoesNotContain("\r\n", text);
        }

        Assert.Empty(Directory.GetFiles(_dir, "*.tmp", SearchOption.AllDirectories));
    }
}
