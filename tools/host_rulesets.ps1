# host_rulesets.ps1 - upload live ruleset cache and point the full profile
# template at kiberkit.duckdns.org instead of GitHub/jsdelivr.
# ASCII only.

param(
    [string]$Vps = 'root@46.226.165.226',
    [string]$RulesDir = 'C:\OpenCode\KiberkitMini\data\ruleset',
    [string]$Template = 'C:\OpenCode\Kiberkit-Mini\server\profile.full.template.yaml'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $RulesDir)) { throw ('ruleset dir not found: ' + $RulesDir) }
if (-not (Test-Path $Template)) { throw ('template not found: ' + $Template) }

ssh -o BatchMode=yes -o ConnectTimeout=10 $Vps 'mkdir -p /var/www/mini/rules' | Out-Null
scp -q (Join-Path $RulesDir '*') ($Vps + ':/var/www/mini/rules/')
ssh -o BatchMode=yes -o ConnectTimeout=10 $Vps 'chown -R caddy:caddy /var/www/mini/rules; chmod -R a+rX /var/www/mini/rules' | Out-Null

$text = [IO.File]::ReadAllText($Template, [Text.Encoding]::UTF8)
$pattern = [regex]'(?m)^([ \t]*)url:\s*\S+\s*\r?\n([ \t]*)path:\s*\./ruleset/([^\r\n]+)'
$count = 0
$missing = @()
$evaluator = {
    param($m)
    $file = $m.Groups[3].Value.Trim()
    $local = Join-Path $RulesDir $file
    if (-not (Test-Path $local)) { $script:missing += $file }
    $script:count++
    return ($m.Groups[1].Value + 'url: https://kiberkit.duckdns.org/mini/rules/' + $file + "`r`n" + $m.Groups[2].Value + 'path: ./ruleset/' + $file)
}
$new = $pattern.Replace($text, $evaluator)
[IO.File]::WriteAllText($Template, $new, (New-Object Text.UTF8Encoding($false)))

'providers_rewritten=' + $count
'missing_local=' + (($missing | Sort-Object -Unique) -join ',')
'github_left=' + ([regex]::Matches($new, 'raw\.githubusercontent\.com').Count)
'jsdelivr_left=' + ([regex]::Matches($new, 'cdn\.jsdelivr\.net').Count)
'our_urls=' + ([regex]::Matches($new, 'https://kiberkit\.duckdns\.org/mini/rules/').Count)
exit 0
