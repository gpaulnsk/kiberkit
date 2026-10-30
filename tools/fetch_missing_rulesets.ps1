# Fetch missing ruleset files to exact paths from runtime config.yaml.
# Config has "path fixed: NAME -> HASH" annotation lines; url follows within next lines.
$cfgPath = "C:\Users\Paul2\AppData\Roaming\KiberportalX\config.yaml"
$rulesDir = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\1791922948349\rules"

$lines = Get-Content $cfgPath
$jobs = @()
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^path fixed: (\S+) -> ([0-9a-f]{32})') {
        $name = $matches[1]
        $hash = $matches[2]
        $url = $null
        for ($j = $i + 1; $j -lt [Math]::Min($i + 9, $lines.Count); $j++) {
            if ($lines[$j] -match '^\s+url: (\S+)') { $url = $matches[1]; break }
            if ($lines[$j] -match '^path fixed:') { break }
        }
        if ($url) { $jobs += [pscustomobject]@{ Name = $name; Hash = $hash; Url = $url } }
    }
}

Write-Host "Providers in config: $($jobs.Count)"
$fetched = 0; $skipped = 0; $failed = 0
foreach ($j in $jobs) {
    $dest = Join-Path $rulesDir $j.Hash
    if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) {
        $skipped++; continue
    }
    & curl.exe -sS -L --fail --max-time 60 --noproxy "*" -o $dest $j.Url 2>&1 | Out-Null
    if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) {
        $fetched++
        Write-Host ("OK   {0,-14} {1,8} bytes" -f $j.Name, (Get-Item $dest).Length)
    } else {
        & curl.exe -sS -L --fail --max-time 60 -x http://127.0.0.1:7890 -o $dest $j.Url 2>&1 | Out-Null
        if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0) {
            $fetched++
            Write-Host ("OK(proxy) {0,-10} {1,8} bytes" -f $j.Name, (Get-Item $dest).Length)
        } else {
            $failed++
            Write-Host ("FAIL {0,-14} {1}" -f $j.Name, $j.Url)
        }
    }
}
Write-Host "Done: fetched $fetched, existed $skipped, failed $failed"
