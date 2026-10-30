# Fix truncated rule-provider URLs in the runtime config.yaml (keyed by provider name).
$map = [ordered]@{
  'telegram'       = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/telegram.yaml'
  'discord'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/discord.yaml'
  'discord-ip'     = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/discord-cidr.yaml'
  'youtube'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/youtube.yaml'
  'ai'             = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/ai.yaml'
  'meta'           = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/meta.yaml'
  'twitter'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/twitter.yaml'
  'netflix'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/netflix.yaml'
  'tiktok'         = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/tiktok.yaml'
  'torrent'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/torrent.yaml'
  'games'          = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/games.yaml'
  'HODCA'          = 'https://raw.githubusercontent.com/itdoginfo/allow-domains/refs/heads/main/Categories/hodca.lst'
  'category-ru'    = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/category-ru.mrs'
  'whitelist'      = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/whitelist.mrs'
  'private-domains'= 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/private.mrs'
  'private-ips'    = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geoip/release/mihomo/private.mrs'
  'direct-ips'     = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geoip/release/mihomo/direct.mrs'
  'ru-apps'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/ru-apps.yaml'
}

$cfg = "$env:APPDATA\KiberportalX\config.yaml"
$text = [IO.File]::ReadAllText($cfg)
$orig = $text
foreach ($name in $map.Keys) {
  $target = $map[$name]
  $pattern = '(?m)^  ' + [regex]::Escape($name) + ':\r?\n(?:    [^\r\n]*\r?\n)*?    url: ([^\r\n]+)'
  $m = [regex]::Match($text, $pattern)
  if ($m.Success -and $m.Groups[1].Value -ne $target) {
    $idx = $m.Groups[1].Index
    $text = $text.Remove($idx, $m.Groups[1].Length).Insert($idx, $target)
    Write-Output "url fixed: $name"
  }
}
if ($text -ne $orig) {
  [IO.File]::WriteAllText($cfg, $text, (New-Object System.Text.UTF8Encoding($false)))
  Write-Output "config.yaml SAVED"
} else {
  Write-Output "config.yaml: no change"
}
