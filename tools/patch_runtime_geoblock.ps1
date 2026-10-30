# Patch runtime config.yaml (core does not re-read profile on restart):
#  1) add category-geoblock-ru rule-provider (mrs, roscomvpn-geosite)
#  2) add RULE-SET,category-geoblock-ru,DIRECT after direct-ips
#  3) pre-fetch the mrs file to md5(url) path used by the core
$cfgPath = "C:\Users\Paul2\AppData\Roaming\KiberportalX\config.yaml"
$rulesDir = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\1791922948349\rules"
$url = "https://cdn.jsdelivr.net/gh/hydraponique/roscomvpn-geosite/release/mihomo/category-geoblock-ru.mrs"
$md5 = [System.Security.Cryptography.MD5]::Create()
$hash = ($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($url)) | ForEach-Object { $_.ToString("x2") }) -join ""
Write-Host "md5(url) = $hash"

$lines = [System.IO.File]::ReadAllLines($cfgPath)
if ($lines -match "category-geoblock-ru") { Write-Host "ALREADY PATCHED"; exit 0 }

$rp = [Array]::IndexOf($lines, "rule-providers:")
if ($rp -lt 0) { Write-Host "ERROR: rule-providers not found"; exit 1 }
$provider = @(
    "  category-geoblock-ru:",
    "    behavior: domain",
    "    format: mrs",
    "    interval: 86400",
    ("    path: `"" + $rulesDir + "\" + $hash + "`""),
    "    proxy: DIRECT",
    "    type: http",
    ("    url: " + $url)
)
$ri = [Array]::IndexOf($lines, "  - RULE-SET,direct-ips,DIRECT,no-resolve")
if ($ri -lt 0) { Write-Host "ERROR: direct-ips rule not found"; exit 1 }

$new = @()
$new += $lines[0..$rp]
$new += $provider
$new += $lines[($rp+1)..$ri]
$new += "  - RULE-SET,category-geoblock-ru,DIRECT"
$new += $lines[($ri+1)..($lines.Count-1)]
[System.IO.File]::WriteAllLines($cfgPath, $new, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "CONFIG PATCHED (lines $($lines.Count) -> $($new.Count))"

# pre-fetch mrs to the exact path
$dest = Join-Path $rulesDir $hash
if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) { Write-Host "mrs already on disk"; exit 0 }
& curl.exe -sS -L --fail --max-time 60 --noproxy "*" -o $dest $url 2>&1 | Out-Null
if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) {
    Write-Host ("mrs fetched: {0} bytes" -f (Get-Item $dest).Length)
} else {
    & curl.exe -sS -L --fail --max-time 60 -x http://127.0.0.1:7890 -o $dest $url 2>&1 | Out-Null
    if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) {
        Write-Host ("mrs fetched via proxy: {0} bytes" -f (Get-Item $dest).Length)
    } else { Write-Host "ERROR: mrs fetch failed" }
}
