# Restore full rule-provider URLs (they were truncated to bare hosts) in all profile copies.
$map = [ordered]@{
  'telegram.yaml'       = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/telegram.yaml'
  'discord.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/discord.yaml'
  'discord-cidr.yaml'   = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/discord-cidr.yaml'
  'youtube.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/youtube.yaml'
  'ai_list.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/ai.yaml'
  'meta.yaml'           = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/meta.yaml'
  'twitter.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/twitter.yaml'
  'netflix.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/netflix.yaml'
  'tiktok.yaml'         = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/tiktok.yaml'
  'torrent.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/torrent.yaml'
  'games.yaml'          = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/games.yaml'
  'hodca.lst'           = 'https://raw.githubusercontent.com/itdoginfo/allow-domains/refs/heads/main/Categories/hodca.lst'
  'category-ru.mrs'     = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/category-ru.mrs'
  'whitelist.mrs'       = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/whitelist.mrs'
  'geosite-private.mrs' = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/private.mrs'
  'geoip-private.mrs'   = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geoip/release/mihomo/private.mrs'
  'direct-ips.mrs'      = 'https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geoip/release/mihomo/direct.mrs'
  'ru-apps.yaml'        = 'https://raw.githubusercontent.com/codelabhq/clash-warp-config/main/ruleset/ru-apps.yaml'
}
$hc = "url: 'http://1.1.1'"
$hcNew = "url: 'http://www.gstatic.com/generate_204'"

$files = @()
$files += Get-ChildItem "$env:APPDATA\KiberportalX\profiles" -Filter *.yaml
$files += Get-ChildItem "C:\Temp\!Test opencode\kiberkit\kit\profiles" -Filter *.yaml -ErrorAction SilentlyContinue
$files += Get-Item "C:\Temp\!Test opencode\Kiber-amnezia-06.yaml" -ErrorAction SilentlyContinue
$files += Get-Item "C:\Temp\Amnezia\Kiber-amnezia-05.yaml" -ErrorAction SilentlyContinue

$enc = New-Object System.Text.UTF8Encoding($false)
foreach ($f in $files) {
  $text = [IO.File]::ReadAllText($f.FullName)
  $orig = $text
  foreach ($k in $map.Keys) {
    $target = $map[$k]
    $pattern = '(url: )([^\r\n]+)(\r?\n[ \t]*path: \./ruleset/' + [regex]::Escape($k) + ')'
    $m = [regex]::Match($text, $pattern)
    if ($m.Success -and $m.Groups[2].Value -ne $target) {
      $idx = $m.Groups[2].Index
      $text = $text.Remove($idx, $m.Groups[2].Length).Insert($idx, $target)
    }
  }
  if ($text.Contains($hc)) { $text = $text.Replace($hc, $hcNew) }
  if ($text -ne $orig) {
    [IO.File]::WriteAllText($f.FullName, $text, $enc)
    Write-Output "FIXED: $($f.FullName)"
  } else {
    Write-Output "no change: $($f.FullName)"
  }
}
