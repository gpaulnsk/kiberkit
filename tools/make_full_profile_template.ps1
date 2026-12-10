# make_full_profile_template.ps1 - build a sanitized full routing profile template
# from the live client1 profile. Secrets are replaced with placeholders.
# ASCII only.

$ErrorActionPreference = 'Stop'
$src = 'C:\OpenCode\KiberkitMini\configs\client1\profiles\client1.yaml'
$out = 'C:\OpenCode\Kiberkit-Mini\server\profile.full.template.yaml'
if (-not (Test-Path $src)) { throw ('source profile not found: ' + $src) }

$text = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)
if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
$lines = @($text -split "`r?`n")

function Get-BlockValue([string[]]$Lines, [string]$TypeName, [string]$Key) {
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match ('^\s*type:\s*' + [regex]::Escape($TypeName) + '\s*$')) { $start = $i; break }
    }
    if ($start -lt 0) { throw ('proxy type not found: ' + $TypeName) }
    $from = [Math]::Max(0, $start - 12)
    $to = [Math]::Min($Lines.Count - 1, $start + 20)
    for ($i = $from; $i -le $to; $i++) {
        if ($Lines[$i] -match ('^\s*' + [regex]::Escape($Key) + ':\s*(.+?)\s*$')) {
            return $Matches[1].Trim('"')
        }
    }
    throw ('key not found: ' + $TypeName + '/' + $Key)
}

$wgPriv = Get-BlockValue $lines 'wireguard' 'private-key'
$wgIp = Get-BlockValue $lines 'wireguard' 'ip'
$wgPub = Get-BlockValue $lines 'wireguard' 'public-key'
$warpPriv = Get-BlockValue $lines 'masque' 'private-key'
$warpPub = Get-BlockValue $lines 'masque' 'public-key'

$text = $text.Replace('private-key: ' + $wgPriv, 'private-key: __KK_LOCAL_KEY__')
$text = $text.Replace('ip: ' + $wgIp, 'ip: __KK_WG_IP__')
$text = $text.Replace('public-key: ' + $wgPub, 'public-key: __KK_SERVER_PUBLIC_KEY__')
$text = $text.Replace('private-key: ' + $warpPriv, 'private-key: __KK_WARP_PRIVATE_KEY__')
$text = $text.Replace('public-key: ' + $warpPub, 'public-key: __KK_WARP_PUBLIC_KEY__')
$text = $text -replace '(?m)^allow-lan:\s*true\s*$', 'allow-lan: false'

[IO.File]::WriteAllText($out, $text, (New-Object Text.UTF8Encoding($false)))

$checks = [ordered]@{
    output = $out
    length = $text.Length
    vps_placeholder = $text.Contains('__KK_LOCAL_KEY__')
    ip_placeholder = $text.Contains('__KK_WG_IP__')
    server_placeholder = $text.Contains('__KK_SERVER_PUBLIC_KEY__')
    warp_private_placeholder = $text.Contains('__KK_WARP_PRIVATE_KEY__')
    warp_public_placeholder = $text.Contains('__KK_WARP_PUBLIC_KEY__')
    vps_secret_absent = -not $text.Contains($wgPriv)
    warp_private_absent = -not $text.Contains($warpPriv)
    warp_public_absent = -not $text.Contains($warpPub)
    wireguard_proxies = ([regex]::Matches($text, '(?m)^\s*type:\s*wireguard\s*$')).Count
    masque_proxies = ([regex]::Matches($text, '(?m)^\s*type:\s*masque\s*$')).Count
    rule_providers = ([regex]::Matches($text, '(?m)^rule-providers:\s*$')).Count
    rules = ([regex]::Matches($text, '(?m)^rules:\s*$')).Count
}
$checks.GetEnumerator() | ForEach-Object { $_.Key + '=' + $_.Value }
exit 0
