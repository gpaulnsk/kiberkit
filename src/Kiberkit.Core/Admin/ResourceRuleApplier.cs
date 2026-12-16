using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Admin;

public sealed record RuleApplyResult(
    string Rule,
    string Domain,
    IReadOnlyList<string> Changed,
    IReadOnlyList<string> Unchanged,
    IReadOnlyList<string> Skipped,
    bool Reloaded,
    string Detail);

/// <summary>
/// Adds the routing rule for a checked resource to the local lists:
/// rules/base.yaml, server/profile.full.template.yaml, the live kit profile and
/// its runtime.yaml; then reloads mihomo through its local API.
/// </summary>
public sealed class ResourceRuleApplier
{
    public const string VpsGroup = "ChatGPT-Швеция";

    // Serializes rule edits inside one process (admin + client share the same files);
    // cross-process writers are protected by unique temp files and move retries.
    private static readonly SemaphoreSlim ApplyGate = new(1, 1);

    public static string? TargetForRoute(string? route) => route?.Trim().ToUpperInvariant() switch
    {
        "DIRECT" => "DIRECT",
        "VPS" => VpsGroup,
        "WARP" => "WARP",
        _ => null,
    };

    public static string ExtractDomain(string url)
    {
        if (!Uri.TryCreate(url?.Trim(), UriKind.Absolute, out var uri)) throw new ArgumentException("invalid url", nameof(url));
        var host = uri.IdnHost.TrimEnd('.').ToLowerInvariant();
        if (host.StartsWith("www.", StringComparison.Ordinal)) host = host[4..];
        return host;
    }

    public static string BuildRule(string domain, string route)
    {
        var target = TargetForRoute(route) ?? throw new ArgumentException("route must be DIRECT, VPS or WARP", nameof(route));
        if (domain.Length == 0) throw new ArgumentException("domain is required", nameof(domain));
        if (IPAddress.TryParse(domain, out var address))
        {
            var suffix = address.AddressFamily == AddressFamily.InterNetworkV6 ? "/128" : "/32";
            return $"IP-CIDR,{domain}{suffix},{target},no-resolve";
        }
        return $"DOMAIN-SUFFIX,{domain},{target}";
    }

    /// <summary>
    /// Inserts or updates an explicit rule at the top of the rules list (after the
    /// models.dev anchor). Status is added, updated, exists or no-rules.
    /// </summary>
    public static (string Text, string Status) UpsertRule(string text, string rule)
    {
        var bom = text.StartsWith('\uFEFF') ? "\uFEFF" : "";
        var body = bom.Length > 0 ? text[1..] : text;
        var newline = body.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" : "\n";
        var lines = body.Split(["\r\n", "\n"], StringSplitOptions.None).ToList();

        var parts = rule.Split(',');
        if (parts.Length < 3) throw new ArgumentException("invalid rule", nameof(rule));
        var head = parts[0] + "," + parts[1] + ",";
        var rulesIdx = lines.FindIndex(line => line.Trim() == "rules:");
        if (rulesIdx < 0) return (text, "no-rules");

        var firstRuleSet = lines.Count;
        for (var i = rulesIdx + 1; i < lines.Count; i++)
        {
            var s = lines[i].Trim();
            if (s.StartsWith("- ", StringComparison.Ordinal) && s.Contains("RULE-SET,", StringComparison.Ordinal))
            {
                firstRuleSet = i;
                break;
            }
        }

        var existingIdx = -1;
        for (var i = 0; i < lines.Count; i++)
        {
            var s = lines[i].Trim();
            if (s.StartsWith("- " + head, StringComparison.Ordinal))
            {
                existingIdx = i;
                break;
            }
        }

        var updated = false;
        if (existingIdx >= 0)
        {
            var current = lines[existingIdx].Trim()[2..].Trim();
            if (current == rule && existingIdx < firstRuleSet) return (text, "exists");
            if (existingIdx < firstRuleSet)
            {
                var indent = lines[existingIdx][..(lines[existingIdx].Length - lines[existingIdx].TrimStart().Length)];
                lines[existingIdx] = indent + "- " + rule;
            }
            else
            {
                lines.RemoveAt(existingIdx);
                if (existingIdx < rulesIdx) rulesIdx--;
            }
            updated = true;
        }
        else
        {
            var anchor = -1;
            for (var i = 0; i < lines.Count; i++)
            {
                var s = lines[i].Trim();
                if (s.StartsWith("- ", StringComparison.Ordinal) &&
                    s.Contains("DOMAIN-SUFFIX,models.dev,", StringComparison.Ordinal))
                {
                    anchor = i;
                    break;
                }
            }

            int insertAt;
            string indent;
            if (anchor < 0 || anchor < rulesIdx)
            {
                insertAt = rulesIdx + 1;
                indent = "  ";
            }
            else
            {
                insertAt = anchor + 1;
                var line = lines[anchor];
                indent = line[..(line.Length - line.TrimStart().Length)];
            }
            lines.Insert(insertAt, indent + "- " + rule);
        }

        return (bom + string.Join(newline, lines), updated ? "updated" : "added");
    }

    public static string ResolveRepoRoot(AdminSettings settings, string? overrideRoot = null)
    {
        foreach (var candidate in new[] { overrideRoot, Environment.GetEnvironmentVariable("KK_REPO"), settings.RepoPath })
        {
            if (!string.IsNullOrWhiteSpace(candidate) &&
                File.Exists(Path.Combine(candidate, "rules", "base.yaml")))
            {
                return candidate;
            }
        }
        try
        {
            var openCode = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "OpenCode");
            if (Directory.Exists(openCode))
            {
                foreach (var dir in Directory.EnumerateDirectories(openCode))
                {
                    if (File.Exists(Path.Combine(dir, "rules", "base.yaml"))) return dir;
                }
            }
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
        return string.Empty;
    }

    public static string ResolveLiveRoot(string? overrideRoot = null)
    {
        return string.IsNullOrWhiteSpace(overrideRoot)
            ? ClientPaths.RootFromEnvironment()
            : overrideRoot;
    }

    public async Task<RuleApplyResult> ApplyAsync(
        string url,
        string route,
        AdminSettings settings,
        string? repoRootOverride = null,
        string? liveRootOverride = null,
        CancellationToken ct = default)
    {
        await ApplyGate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            return await ApplyCoreAsync(url, route, settings, repoRootOverride, liveRootOverride, ct).ConfigureAwait(false);
        }
        finally
        {
            ApplyGate.Release();
        }
    }

    private static async Task<RuleApplyResult> ApplyCoreAsync(
        string url,
        string route,
        AdminSettings settings,
        string? repoRootOverride,
        string? liveRootOverride,
        CancellationToken ct)
    {
        var domain = ExtractDomain(url);
        var rule = BuildRule(domain, route);
        var changed = new List<string>();
        var unchanged = new List<string>();
        var skipped = new List<string>();

        var repoRoot = ResolveRepoRoot(settings, repoRootOverride);
        if (repoRoot.Length > 0)
        {
            await ApplyFileAsync(Path.Combine(repoRoot, "rules", "base.yaml"), rule, changed, unchanged, skipped, ct).ConfigureAwait(false);
            await ApplyFileAsync(Path.Combine(repoRoot, "server", "profile.full.template.yaml"), rule, changed, unchanged, skipped, ct).ConfigureAwait(false);
        }
        else
        {
            skipped.Add("repo: not found");
        }

        var liveRoot = ResolveLiveRoot(liveRootOverride);
        var activeProfile = ReadActiveProfile(liveRoot);
        var configsDir = Path.Combine(liveRoot, "configs");
        if (Directory.Exists(configsDir))
        {
            var profiles = string.IsNullOrWhiteSpace(activeProfile)
                ? Directory.GetDirectories(configsDir)
                : [Path.Combine(configsDir, activeProfile)];
            var matched = 0;
            foreach (var profileDir in profiles)
            {
                var profilesDir = Path.Combine(profileDir, "profiles");
                if (!Directory.Exists(profilesDir)) continue;
                foreach (var yaml in Directory.EnumerateFiles(profilesDir, "*.yaml"))
                {
                    matched++;
                    await ApplyFileAsync(yaml, rule, changed, unchanged, skipped, ct).ConfigureAwait(false);
                }
            }
            if (matched == 0) skipped.Add("live profile: not found");
        }
        else
        {
            skipped.Add("live configs: not found");
        }

        var runtimePath = Path.Combine(liveRoot, "data", "runtime.yaml");
        if (File.Exists(runtimePath))
            await ApplyFileAsync(runtimePath, rule, changed, unchanged, skipped, ct).ConfigureAwait(false);
        else
            skipped.Add("runtime.yaml: not found");

        var (reloaded, detail) = await ReloadMihomoAsync(liveRoot, runtimePath, ct).ConfigureAwait(false);
        return new RuleApplyResult(rule, domain, changed, unchanged, skipped, reloaded, detail);
    }

    public static async Task<(bool Reloaded, string Detail)> ReloadMihomoAsync(string liveRoot, string runtimePath, CancellationToken ct = default)
    {
        if (!File.Exists(runtimePath)) return (false, "runtime.yaml not found");
        var (apiPort, secret) = ReadMihomoApi(liveRoot);
        if (apiPort <= 0 || string.IsNullOrWhiteSpace(secret)) return (false, "mihomo API secret not found");

        try
        {
            using var handler = new HttpClientHandler { UseProxy = false };
            using var http = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(8) };
            using var request = new HttpRequestMessage(HttpMethod.Put, $"http://127.0.0.1:{apiPort}/configs?force=true")
            {
                Content = new StringContent(JsonSerializer.Serialize(new { path = runtimePath }), Encoding.UTF8, "application/json"),
            };
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", secret);
            using var response = await http.SendAsync(request, ct).ConfigureAwait(false);
            if (response.IsSuccessStatusCode) return (true, "mihomo reloaded");
            var text = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            return (false, $"mihomo API HTTP {(int)response.StatusCode}: {Truncate(text, 120)}");
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or SocketException)
        {
            return (false, "mihomo не запущен: " + ex.Message);
        }
    }

    public static async Task<ProbeResult> ProbeViaGroupAsync(
        string group,
        string url,
        int timeoutMs,
        string? liveRootOverride = null,
        HttpClient? http = null,
        CancellationToken ct = default)
    {
        var liveRoot = ResolveLiveRoot(liveRootOverride);
        var (apiPort, secret) = ReadMihomoApi(liveRoot);
        if (apiPort <= 0 || string.IsNullOrWhiteSpace(secret))
            return new ProbeResult { Http = 0, Time = 0, Error = "mihomo API not configured" };

        var ownsClient = http is null;
        var client = http ?? new HttpClient(new HttpClientHandler { UseProxy = false })
        {
            Timeout = TimeSpan.FromMilliseconds(timeoutMs + 5000),
        };
        try
        {
            var endpoint = $"http://127.0.0.1:{apiPort}/proxies/{Uri.EscapeDataString(group)}/delay" +
                           $"?url={Uri.EscapeDataString(url)}&timeout={timeoutMs}";
            using var request = new HttpRequestMessage(HttpMethod.Get, endpoint);
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", secret);
            using var response = await client.SendAsync(request, ct).ConfigureAwait(false);
            var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return new ProbeResult { Http = 0, Time = 0, Error = $"HTTP {(int)response.StatusCode}" };
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.TryGetProperty("delay", out var delay) && delay.TryGetInt32(out var ms) && ms > 0)
                return new ProbeResult { Http = 200, Time = Math.Round(ms / 1000.0, 3) };
            return new ProbeResult { Http = 0, Time = 0, Error = "no delay in response" };
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or SocketException or JsonException)
        {
            return new ProbeResult { Http = 0, Time = 0, Error = ex.GetType().Name };
        }
        finally
        {
            if (ownsClient) client.Dispose();
        }
    }

    private static (int ApiPort, string Secret) ReadMihomoApi(string liveRoot)
    {
        var apiPort = 0;
        try
        {
            var settingsPath = Path.Combine(liveRoot, "settings.json");
            if (File.Exists(settingsPath))
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(settingsPath, Encoding.UTF8));
                if (doc.RootElement.TryGetProperty("apiPort", out var port))
                {
                    if (port.ValueKind == JsonValueKind.Number && port.TryGetInt32(out var value)) apiPort = value;
                    else if (port.ValueKind == JsonValueKind.String && int.TryParse(port.GetString(), out value)) apiPort = value;
                }
            }
        }
        catch (Exception ex) when (ex is IOException or JsonException)
        {
        }

        var secret = string.Empty;
        try
        {
            var secretPath = Path.Combine(liveRoot, "data", "secret.txt");
            if (File.Exists(secretPath)) secret = File.ReadAllText(secretPath, Encoding.UTF8).Trim();
        }
        catch (IOException)
        {
        }

        return (apiPort, secret);
    }

    private static string ReadActiveProfile(string liveRoot)
    {
        try
        {
            var settingsPath = Path.Combine(liveRoot, "settings.json");
            if (!File.Exists(settingsPath)) return string.Empty;
            using var doc = JsonDocument.Parse(File.ReadAllText(settingsPath, Encoding.UTF8));
            if (doc.RootElement.TryGetProperty("profile", out var profile) && profile.ValueKind == JsonValueKind.String)
                return profile.GetString() ?? string.Empty;
        }
        catch (Exception ex) when (ex is IOException or JsonException)
        {
        }
        return string.Empty;
    }

    private static async Task ApplyFileAsync(
        string path,
        string rule,
        List<string> changed,
        List<string> unchanged,
        List<string> skipped,
        CancellationToken ct)
    {
        if (!File.Exists(path))
        {
            skipped.Add(Path.GetFileName(path) + ": not found");
            return;
        }

        var raw = await File.ReadAllBytesAsync(path, ct).ConfigureAwait(false);
        var hasBom = raw.Length >= 3 && raw[0] == 0xEF && raw[1] == 0xBB && raw[2] == 0xBF;
        var text = new UTF8Encoding(false).GetString(raw, hasBom ? 3 : 0, raw.Length - (hasBom ? 3 : 0));
        var (newText, status) = UpsertRule(text, rule);
        if (status == "exists")
        {
            unchanged.Add(path);
            return;
        }
        if (status == "no-rules")
        {
            skipped.Add(path + ": no rules:");
            return;
        }

        if (newText.StartsWith('\uFEFF')) newText = newText[1..];
        var bytes = new UTF8Encoding(false).GetBytes(newText);
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            if (hasBom)
            {
                var withBom = new byte[bytes.Length + 3];
                withBom[0] = 0xEF;
                withBom[1] = 0xBB;
                withBom[2] = 0xBF;
                Buffer.BlockCopy(bytes, 0, withBom, 3, bytes.Length);
                await File.WriteAllBytesAsync(temp, withBom, ct).ConfigureAwait(false);
            }
            else
            {
                await File.WriteAllBytesAsync(temp, bytes, ct).ConfigureAwait(false);
            }
            await MoveWithRetryAsync(temp, path, ct).ConfigureAwait(false);
        }
        catch
        {
            try
            {
                if (File.Exists(temp)) File.Delete(temp);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
            }
            throw;
        }
        changed.Add($"{path} ({status})");
    }

    private static async Task MoveWithRetryAsync(string source, string target, CancellationToken ct)
    {
        for (var attempt = 0; ; attempt++)
        {
            try
            {
                File.Move(source, target, overwrite: true);
                return;
            }
            catch (IOException) when (attempt < 4)
            {
                await Task.Delay(80 * (attempt + 1), ct).ConfigureAwait(false);
            }
            catch (UnauthorizedAccessException) when (attempt < 4)
            {
                await Task.Delay(80 * (attempt + 1), ct).ConfigureAwait(false);
            }
        }
    }

    private static string Truncate(string value, int length) => value.Length <= length ? value : value[..length];
}
