# Add category-geoblock-ru (foreign sites requiring Russian IP) to active profiles:
#  - rule-provider entry (mrs from roscomvpn-geosite, same source as category-ru)
#  - RULE-SET,category-geoblock-ru,DIRECT right after direct-ips (before WARP rules)
# Purpose: if WARP egress switches to a non-Russian Cloudflare node, these sites
# would break (they need a Russian IP). Forcing them DIRECT protects against that.
$files = @(
    "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\1791922948349.yaml",
    "C:\Temp\!Test opencode\Kiber-amnezia-06.yaml",
    "C:\Temp\Amnezia\Kiber-amnezia-05.yaml",
    "C:\Temp\!Test opencode\kiberkit\kit\profiles\1791922948349.yaml"
)
$provider = @(
    "  category-geoblock-ru:",
    "    type: http",
    "    behavior: domain",
    "    format: mrs",
    "    url: https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/category-geoblock-ru.mrs",
    "    path: ./ruleset/category-geoblock-ru.mrs",
    "    interval: 86400"
)
$rule = "  - RULE-SET,category-geoblock-ru,DIRECT"

foreach ($f in $files) {
    if (-not (Test-Path $f)) { Write-Host "SKIP (no file): $f"; continue }
    $lines = [System.IO.File]::ReadAllLines($f)
    if ($lines -match "category-geoblock-ru") { Write-Host "ALREADY: $f"; continue }

    # 1) provider: insert after the whitelist provider block (before next 2-space key after it)
    $idx = [Array]::IndexOf($lines, "  whitelist:")
    if ($idx -lt 0) { Write-Host "ERROR: whitelist provider not found in $f"; continue }
    $end = -1
    for ($i = $idx + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^  [a-zA-Z0-9_-]+:\s*$" -or $lines[$i] -match "^[a-z]") { $end = $i; break }
    }
    if ($end -lt 0) { Write-Host "ERROR: cannot find insertion point after whitelist in $f"; continue }
    $new = @()
    $new += $lines[0..($end-1)]
    $new += $provider
    $new += $lines[($end..($lines.Count-1))]

    # 2) rule: insert after direct-ips
    $ridx = [Array]::IndexOf($new, "  - RULE-SET,direct-ips,DIRECT,no-resolve")
    if ($ridx -lt 0) { Write-Host "ERROR: direct-ips rule not found in $f"; continue }
    $new2 = @()
    $new2 += $new[0..$ridx]
    $new2 += $rule
    $new2 += $new[($ridx+1)..($new.Count-1)]

    [System.IO.File]::WriteAllLines($f, $new2, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "OK: $f  (lines $($lines.Count) -> $($new2.Count))"
}
