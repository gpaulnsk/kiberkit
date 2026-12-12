using System.Text;
using System.Text.RegularExpressions;

namespace Kiberkit.Core.WireGuard;

public sealed record WireGuardPeerConfig(
    string Server,
    int Port,
    string PublicKey,
    string AddressCidr,
    int Mtu,
    IReadOnlyDictionary<string, int> AmneziaOptions);

/// <summary>
/// Extracts the WireGuard proxy from an issued mihomo profile and builds the
/// UAPI config the Android AmneziaWG core expects (hex keys).
/// </summary>
public static partial class WireGuardUapi
{
    public static WireGuardPeerConfig ParseProfile(string yaml)
    {
        ArgumentNullException.ThrowIfNull(yaml);
        var lines = yaml.Replace("\r\n", "\n").Split('\n');

        var typeIndex = -1;
        for (var i = 0; i < lines.Length; i++)
        {
            if (TypeWireGuardRegex().IsMatch(lines[i]))
            {
                typeIndex = i;
                break;
            }
        }
        if (typeIndex < 0) throw new FormatException("profile has no wireguard proxy");

        var start = typeIndex;
        while (start > 0 && !ListItemRegex().IsMatch(lines[start])) start--;
        if (!ListItemRegex().IsMatch(lines[start])) throw new FormatException("wireguard proxy has no list item");

        var end = lines.Length;
        for (var i = typeIndex + 1; i < lines.Length; i++)
        {
            if (ListItemRegex().IsMatch(lines[i]) || TopLevelRegex().IsMatch(lines[i]))
            {
                end = i;
                break;
            }
        }

        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var amnezia = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var inAmnezia = false;
        var amneziaIndent = -1;

        for (var i = start; i < end; i++)
        {
            var line = lines[i];
            var match = FieldRegex().Match(line);
            if (!match.Success) continue;

            var indent = line.Length - line.TrimStart().Length;
            var key = match.Groups["key"].Value;
            var value = Unquote(match.Groups["value"].Value);

            if (inAmnezia && indent > amneziaIndent)
            {
                if (int.TryParse(value, out var number)) amnezia[key] = number;
                continue;
            }

            inAmnezia = false;
            if (string.Equals(key, "amnezia-wg-option", StringComparison.OrdinalIgnoreCase))
            {
                inAmnezia = true;
                amneziaIndent = indent;
                continue;
            }

            values[key] = value;
        }

        if (!values.TryGetValue("server", out var server) || string.IsNullOrWhiteSpace(server))
            throw new FormatException("wireguard proxy has no server");
        if (!values.TryGetValue("port", out var portText) || !int.TryParse(portText, out var port) || port is < 1 or > 65535)
            throw new FormatException("wireguard proxy has an invalid port");
        if (!values.TryGetValue("public-key", out var publicKey) || !Crypto.WireGuardKeys.IsValid(publicKey))
            throw new FormatException("wireguard proxy has an invalid public key");
        if (!values.TryGetValue("ip", out var address) || string.IsNullOrWhiteSpace(address))
            throw new FormatException("wireguard proxy has no ip");

        var mtu = 1280;
        if (values.TryGetValue("mtu", out var mtuText) && int.TryParse(mtuText, out var parsedMtu) && parsedMtu >= 576)
            mtu = parsedMtu;

        return new WireGuardPeerConfig(server.Trim(), port, publicKey.Trim(), Unquote(address), mtu, amnezia);
    }

    private static readonly HashSet<string> SupportedOptions = new(StringComparer.OrdinalIgnoreCase)
    {
        "jc", "jmin", "jmax", "s1", "s2",
    };

    public static string Build(WireGuardPeerConfig peer, string privateKeyBase64, int keepaliveSeconds = 25)
    {
        ArgumentNullException.ThrowIfNull(peer);
        if (!Crypto.WireGuardKeys.IsValid(privateKeyBase64)) throw new ArgumentException("invalid private key", nameof(privateKeyBase64));
        if (!Crypto.WireGuardKeys.IsValid(peer.PublicKey)) throw new ArgumentException("invalid peer public key", nameof(peer.PublicKey));

        var builder = new StringBuilder();
        foreach (var option in peer.AmneziaOptions)
        {
            if (SupportedOptions.Contains(option.Key)) builder.AppendLine($"{option.Key}={option.Value}");
        }
        builder.AppendLine($"private_key={ToHex(privateKeyBase64)}");
        builder.AppendLine("replace_peers=true");
        builder.AppendLine($"public_key={ToHex(peer.PublicKey)}");
        builder.AppendLine("allowed_ip=0.0.0.0/0");
        builder.AppendLine("allowed_ip=::/0");
        builder.AppendLine($"endpoint={peer.Server}:{peer.Port}");
        if (keepaliveSeconds > 0) builder.AppendLine($"persistent_keepalive_interval={keepaliveSeconds}");
        return builder.ToString();
    }

    public static string ToHex(string base64Key) =>
        Convert.ToHexString(Convert.FromBase64String(base64Key.Trim())).ToLowerInvariant();

    private static string Unquote(string value) =>
        value.Length >= 2 && ((value[0] == '"' && value[^1] == '"') || (value[0] == '\'' && value[^1] == '\''))
            ? value[1..^1]
            : value.Trim();

    [GeneratedRegex(@"^\s+type:\s*wireguard\s*(#.*)?$", RegexOptions.IgnoreCase)]
    private static partial Regex TypeWireGuardRegex();

    [GeneratedRegex(@"^\s*-\s+\S")]
    private static partial Regex ListItemRegex();

    [GeneratedRegex(@"^[A-Za-z0-9_""'-]+:")]
    private static partial Regex TopLevelRegex();

    [GeneratedRegex(@"^\s+(?<key>[A-Za-z0-9_-]+):\s*(?<value>.*)$")]
    private static partial Regex FieldRegex();
}
