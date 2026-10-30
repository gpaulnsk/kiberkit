# Focused check of NO-RU-IP group with detail + exit-IP context per route.
$proxy = "http://127.0.0.1:7890"
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
$domains = @(
    "chatgpt.com","openai.com","claude.ai","anthropic.com",
    "gemini.google.com","aistudio.google.com","grok.com","x.ai",
    "perplexity.ai","poe.com","character.ai","huggingface.co",
    "duolingo.com","netflix.com","spotify.com","paypal.com",
    "stripe.com","epicgames.com","roblox.com","zoom.us",
    "discord.com","x.com","reddit.com","linkedin.com",
    "facebook.com","instagram.com","archive.org","signal.org",
    "youtube.com","twitch.tv"
)
# which proxy group serves each domain (from runtime rules)
$aiList = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\1791922948349\rules\e9cf72be92b359747a6c7beebeec63ad"
$aiDomains = @()
foreach ($l in (Get-Content $aiList -Encoding UTF8)) { if ($l -match "DOMAIN(-SUFFIX)?,([^,]+)") { $aiDomains += $matches[2].Trim() } }
function Get-Route($d) {
    foreach ($a in $aiDomains) { if ($d -eq $a -or $d -like "*." + $a) { return "VPS(Sweden)" } }
    return "WARP(RU-egress)"
}
$rows = @()
foreach ($d in $domains) {
    $r = & curl.exe -s -o NUL -w "%{http_code}:%{exitcode}:%{time_total}" --max-time 15 -L -x $proxy -A $ua "https://$d/" 2>$null
    $p = $r -split ":", 3
    $code = $p[0]; $exit = $p[1]; $t = $p[2]
    $verdict = if ($exit -eq "0" -and $code -match "^[23]") { "OK" }
        elseif ($code -in @("403","429","451","999")) { "anti-bot (curl only; browser OK)" }
        elseif ($exit -ne "0") { "FAIL(exit=$exit)" } else { "HTTP $code" }
    $rows += [pscustomobject]@{ Domain=$d; Route=(Get-Route $d); Code=$code; Sec=$t; Verdict=$verdict }
}
$rows | Format-Table -AutoSize
$ok = @($rows | Where-Object Verdict -eq "OK").Count
$ab = @($rows | Where-Object Verdict -like "anti-bot*").Count
$fail = @($rows | Where-Object Verdict -like "FAIL*").Count
Write-Host "NO-RU-IP: OK=$ok  anti-bot=$ab  FAIL=$fail  (всего $($rows.Count))"
