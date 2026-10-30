# Recheck: classify previous FAILs (routing vs dead site), run HODCA group, verify exit IPs per route.
$ErrorActionPreference = "Continue"
$proxy = "http://127.0.0.1:7890"
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$lists = Join-Path $dir "lists"
$rulesDir = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\1791922948349\rules"

Write-Host "=== 1. Exit-IP probes (what does each route see?) ==="
# sypexgeo is in category-ru/whitelist -> must be DIRECT (user's Russian IP)
try {
    $sx = Invoke-WebRequest -Uri "https://api.sypexgeo.net/json/" -Proxy $proxy -UserAgent $ua -TimeoutSec 15 -UseBasicParsing
    $j = $sx.Content | ConvertFrom-Json
    Write-Host ("DIRECT-probe (sypexgeo via proxy, rule=whitelist->DIRECT): IP={0} city={1}" -f $j.address, $j.city)
} catch { Write-Host "DIRECT-probe failed: $($_.Exception.Message)" }
# cloudflare.com is in HODCA -> WARP; cdn-cgi/trace shows the exit IP Cloudflare sees
try {
    $tr = (Invoke-WebRequest -Uri "https://cloudflare.com/cdn-cgi/trace" -Proxy $proxy -UserAgent $ua -TimeoutSec 15 -UseBasicParsing).Content
    $ipLine = ($tr -split "`n" | Where-Object { $_ -match "^ip=" }) -replace "ip=",""
    $locLine = ($tr -split "`n" | Where-Object { $_ -match "^loc=" }) -replace "loc=",""
    Write-Host ("WARP-probe (cloudflare trace via proxy, rule=HODCA->WARP): IP={0} country={1}" -f $ipLine, $locLine)
} catch { Write-Host "WARP-probe failed: $($_.Exception.Message)" }
# VPS probe: gemini.google.com -> google.com DIRECT; to see VPS exit use chatgpt (RULE-SET,ai -> Швеция);
# Cloudflare answers 403 to curl there, but the cf-ray/trace is unavailable — VPS exit verified earlier on 2ip.io.

Write-Host "`n=== 2. FAIL classification: proxy vs true-direct (no system proxy) ==="
$fails = @(
    @("GEOBLOCK","adobeccstatic.com"), @("GEOBLOCK","manus.cdn"), @("GEOBLOCK","metademolab.com"),
    @("GEOBLOCK","naukimg.com"), @("GEOBLOCK","oaiusercontent.com"), @("GEOBLOCK","onlinesim.io"),
    @("GEOBLOCK","sysdig.com"), @("GEOBLOCK","tiktokder.com"), @("GEOBLOCK","tiktok-minis.com"),
    @("RUWHITE","alfa-pc.com"), @("RUWHITE","edadeal.io"), @("RUWHITE","khv.ru"), @("RUWHITE","kirov.ru"),
    @("RUWHITE","kostroma.ru"), @("RUWHITE","krasnodar.su"), @("RUWHITE","krasnoyarsk.ru"), @("RUWHITE","omsk.ru"),
    @("RUWHITE","sber.world"), @("RUWHITE","simbirsk.ru"), @("RUWHITE","turbopages.org"), @("RUWHITE","tu-tu.ru"),
    @("RUWHITE","vk-analytics.ru"), @("RUWHITE","vkuser.net"), @("RUWHITE","vtbrussia.com"),
    @("RUWHITE","yuzhno-sakhalinsk.ru"), @("RUWHITE","1internet.tv")
)
$rows = @()
foreach ($f in $fails) {
    $d = $f[1]
    $pp = & curl.exe -s -o NUL -w "%{http_code}:%{exitcode}" --max-time 12 -x $proxy -A $ua "https://$d/" 2>$null
    $dd = & curl.exe -s -o NUL -w "%{http_code}:%{exitcode}" --max-time 12 --noproxy "*" -A $ua "https://$d/" 2>$null
    $pc, $pe = $pp -split ":"; $dc, $de = $dd -split ":"
    $pcOK = ($pe -eq "0" -and $pc -ne "000"); $dcOK = ($de -eq "0" -and $dc -ne "000")
    $verdict = if ($pcOK -and $dcOK) { "OK-BOTH" }
        elseif ($dcOK -and -not $pcOK) { "PROXY-FAIL! (alive direct -> routing problem)" }
        elseif ($pcOK -and -not $dcOK) { "TUNNEL-ONLY (blocked in RU, works via tunnel)" }
        else { "DEAD/UNREACHABLE (both fail)" }
    $rows += [pscustomobject]@{ Group=$f[0]; Domain=$d; Proxy=$pp; Direct=$dd; Verdict=$verdict }
}
$rows | Format-Table -AutoSize

Write-Host "`n=== 3. HODCA group (foreign domains blocked in Russia) ==="
$hodca = @()
foreach ($l in (Get-Content "$rulesDir\a4a68960ae0b20117b463fdeb324f5c4" -Encoding UTF8)) {
    $t = $l.Trim()
    if ($t -match "^[a-z0-9][a-z0-9.-]+\.[a-z]{2,}$") { $hodca += $t }
}
$hodca = $hodca | Sort-Object -Unique
Write-Host "HODCA pool: $($hodca.Count) domains"
Get-Random -SetSeed 42 | Out-Null
$sample = $hodca | Get-Random -Count ([Math]::Min(40, $hodca.Count))
$fmt = "%{url_effective}`t%{http_code}`t%{exitcode}`n"
$cargs = @("--parallel","--parallel-max","12","--connect-timeout","8","--max-time","15","-s","-L","-x",$proxy,"-A",$ua,"-w",$fmt)
foreach ($d in $sample) { $cargs += @("-o","NUL","https://" + $d + "/") }
$out = & curl.exe @cargs 2>$null
$hres = @(); $hok = 0; $hfail = 0
foreach ($line in $out) {
    if ($line -match "^https://([^\s/]+)") {
        $p = $line -split "`t"
        $ok = ($p[2] -eq "0" -and $p[1] -ne "000")
        if ($ok) { $hok++ } else { $hfail++; $hres += [pscustomobject]@{ Domain=$matches[1]; Code=$p[1]; Exit=$p[2] } }
    }
}
Write-Host "HODCA: OK=$hok FAIL=$hfail (из $($sample.Count))"
if ($hres) { $hres | Format-Table -AutoSize }

Write-Host "`n=== 4. Extra curated (services that restricted Russia) ==="
$extra = @("roblox.com","epicgames.com","booking.com","airbnb.com","stripe.com","signal.org","zoom.us","wikipedia.org","archive.org")
$fmt2 = "%{url_effective}`t%{http_code}`t%{exitcode}`n"
$e2 = @("--parallel","--parallel-max","9","--connect-timeout","8","--max-time","15","-s","-L","-x",$proxy,"-A",$ua,"-w",$fmt2)
foreach ($d in $extra) { $e2 += @("-o","NUL","https://" + $d + "/") }
$out2 = & curl.exe @e2 2>$null
foreach ($line in $out2) {
    if ($line -match "^https://([^\s/]+)") {
        $p = $line -split "`t"
        Write-Host ("{0,-20} code={1,-4} exit={2}" -f $matches[1], $p[1], $p[2])
    }
}

Write-Host "`n=== 5. geoblock-ru vs whitelist coverage ==="
function Get-PlainDomains($path) {
    $res = @()
    foreach ($l in (Get-Content $path -Encoding UTF8)) { $t = $l.Trim(); if ($t -match "^(domain|full):(.+)$") { $res += $matches[2].Trim() } }
    return $res
}
$geo = Get-PlainDomains (Join-Path $lists "category-geoblock-ru.txt")
$wl  = Get-PlainDomains (Join-Path $lists "whitelist.txt")
$wlSet = @{}; foreach ($d in $wl) { $wlSet[$d] = $true }
$covered = 0; foreach ($d in $geo) { if ($wlSet[$d]) { $covered++ } }
Write-Host ("geoblock-ru domains: {0}, из них есть в whitelist (=> DIRECT): {1} ({2:P0})" -f $geo.Count, $covered, ($covered / $geo.Count))
