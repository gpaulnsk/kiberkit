# Mass availability check through the local proxy (KiberportalX, Rules mode).
# Groups:
#   RU-WHITE    - whitelist + category-ru (Russian resources, must be DIRECT)
#   GEOBLOCK-RU - foreign sites requiring Russian IP (currently fall to MATCH,WARP!)
#   HODCA       - foreign domains blocked in Russia (must be WARP)
#   CURATED     - well-known foreign services that restricted Russia
param(
    [int]$WhiteCount = 50,
    [int]$RuCount = 60,
    [int]$GeoCount = 30,
    [int]$HodcaCount = 30
)
$ErrorActionPreference = "Continue"
$proxy = "http://127.0.0.1:7890"
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$lists = Join-Path $dir "lists"
$rulesDir = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\1791922948349\rules"

function Get-DomainsFromFile($path, $isClashYaml) {
    $res = @()
    foreach ($l in (Get-Content $path -Encoding UTF8)) {
        $t = $l.Trim()
        if ($t -match "^(domain|full):(.+)$") { $res += $matches[2].Trim() }
        elseif ($isClashYaml -and $t -match "^-\s+DOMAIN(-SUFFIX)?,([^,]+)") { $res += $matches[2].Trim() }
        elseif (-not $isClashYaml -and $t -match "^[a-z0-9][a-z0-9.-]+\.[a-z]{2,}$") { $res += $t }
    }
    return $res | Sort-Object -Unique
}

$groups = @{}
$groups["RU-WHITE"]    = @((Get-DomainsFromFile (Join-Path $lists "whitelist.txt") $false) + (Get-DomainsFromFile (Join-Path $lists "category-ru.txt") $false) | Sort-Object -Unique)
$groups["GEOBLOCK-RU"] = @(Get-DomainsFromFile (Join-Path $lists "category-geoblock-ru.txt") $false)
$groups["HODCA"]       = @(Get-DomainsFromFile (Join-Path $rulesDir "a4a68960ae0b20117b463fdeb324f5c4") $false)
# NO-RU-IP: foreign services that geo-restrict/block access from Russian IPs
# (must exit via WARP/VPS; a Russian exit IP = leak => these fail)
$groups["NO-RU-IP"]    = @(
    "chatgpt.com","openai.com","claude.ai","anthropic.com",
    "gemini.google.com","aistudio.google.com","grok.com","x.ai",
    "perplexity.ai","poe.com","character.ai","huggingface.co",
    "duolingo.com","netflix.com","spotify.com","paypal.com",
    "stripe.com","epicgames.com","roblox.com","zoom.us",
    "discord.com","x.com","reddit.com","linkedin.com",
    "facebook.com","instagram.com","archive.org","signal.org",
    "youtube.com","twitch.tv"
)
$groups["CURATED"]     = @(
    "chatgpt.com","openai.com","claude.ai","gemini.google.com","grok.com","deepseek.com","perplexity.ai",
    "youtube.com","x.com","reddit.com","netflix.com","twitch.tv","instagram.com","facebook.com",
    "linkedin.com","bbc.com","discord.com","duolingo.com","spotify.com","paypal.com"
)

# sampling (fixed seed for reproducibility)
Get-Random -SetSeed 42 | Out-Null
$tests = @()
$tests += $groups["RU-WHITE"]    | Get-Random -Count ([Math]::Min($WhiteCount, $groups["RU-WHITE"].Count)) | ForEach-Object { ,@("RU-WHITE", $_) }
$tests += $groups["RU-WHITE"]   | Select-Object -First 10 | ForEach-Object { ,@("RU-WHITE-core", $_) }  # include list head deterministically
$tests += $groups["GEOBLOCK-RU"] | Get-Random -Count ([Math]::Min($GeoCount, $groups["GEOBLOCK-RU"].Count)) | ForEach-Object { ,@("GEOBLOCK-RU", $_) }
$tests += $groups["HODCA"]       | Get-Random -Count ([Math]::Min($HodcaCount, $groups["HODCA"].Count)) | ForEach-Object { ,@("HODCA", $_) }
$tests += $groups["NO-RU-IP"]    | ForEach-Object { ,@("NO-RU-IP", $_) }
$tests += $groups["CURATED"]     | ForEach-Object { ,@("CURATED", $_) }

Write-Host "Total tests: $($tests.Count)  (whitelist pool $($groups['RU-WHITE'].Count), geoblock pool $($groups['GEOBLOCK-RU'].Count), hodca pool $($groups['HODCA'].Count))"

# build curl args: one -o NUL per url so bodies are suppressed
$fmt = "%{url_effective}`t%{http_code}`t%{time_total}`t%{exitcode}`n"
$args = @("--parallel","--parallel-max","12","--connect-timeout","8","--max-time","15","-s","-L",
          "-x",$proxy,"-A",$ua,"-w",$fmt)
foreach ($t in $tests) { $args += @("-o","NUL","https://" + $t[1] + "/") }

$out = & curl.exe @args 2>$null

# parse
$results = @{}
foreach ($line in $out) {
    if ($line -match "^https://([^\s/]+)") {
        $p = $line -split "`t"
        $results[$matches[1]] = [pscustomobject]@{ Domain=$matches[1]; Code=$p[1]; Time=$p[2]; Exit=$p[3] }
    }
}

# fallback with WinHTTP (IWR) for TLS failures (schannel quirks), then direct (no proxy) probe
$report = @()
foreach ($t in $tests) {
    $g, $d = $t[0], $t[1]
    $r = $results[$d]
    $code = if ($r) { $r.Code } else { "000" }
    $exit = if ($r) { $r.Exit } else { "-" }
    $time = if ($r) { $r.Time } else { "-" }
    $note = ""
    if ($exit -ne "0" -or $code -eq "000") {
        try {
            $w = Invoke-WebRequest -Uri "https://$d/" -Proxy $proxy -UserAgent $ua -TimeoutSec 15 -MaximumRedirection 5 -UseBasicParsing
            $code = [string]$w.StatusCode; $note = "IWR-ok"
        } catch {
            $sc = $null; try { $sc = $_.Exception.Response.StatusCode.value__ } catch {}
            if ($sc) { $code = [string]$sc; $note = "IWR-err" } else {
                # last resort: direct without proxy (is the site alive at all from Russian IP?)
                try {
                    $w2 = Invoke-WebRequest -Uri "https://$d/" -UserAgent $ua -TimeoutSec 15 -MaximumRedirection 5 -UseBasicParsing
                    $code = [string]$w2.StatusCode; $note = "DIRECT-ONLY"
                } catch {
                    $sc2 = $null; try { $sc2 = $_.Exception.Response.StatusCode.value__ } catch {}
                    if ($sc2) { $code = [string]$sc2; $note = "DIRECT-err" } else { $code = "000"; $note = "FAIL" }
                }
            }
        }
    }
    $report += [pscustomobject]@{ Group=$g; Domain=$d; Code=$code; Sec=$time; Note=$note }
}

$report | Sort-Object Group, Domain | Format-Table -AutoSize

Write-Host "`n=== SUMMARY ==="
foreach ($g in ($report.Group | Sort-Object -Unique)) {
    $gr = @($report | Where-Object Group -eq $g)
    $ok = @($gr | Where-Object { $_.Code -match "^2" -or $_.Code -match "^3" }).Count
    $blocked = @($gr | Where-Object { $_.Code -in @("403","429","451","999") }).Count
    $fail = @($gr | Where-Object { $_.Code -eq "000" }).Count
    $other = $gr.Count - $ok - $blocked - $fail
    Write-Host ("{0,-13} total={1,3}  OK(2xx/3xx)={2,3}  anti-bot(403/429/451)={3,3}  FAIL(000)={4,3}  other={5,3}" -f $g, $gr.Count, $ok, $blocked, $fail, $other)
}
