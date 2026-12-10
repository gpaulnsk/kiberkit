# make_bootstrap_profile.ps1 - build a DIRECT/WARP bootstrap profile from
# an existing Mini profile. Output contains WARP keys and must stay gitignored.

param(
    [string]$SourceProfile = 'C:\OpenCode\KiberkitMini\configs\client1\profiles\client1.yaml',
    [string]$OutPath = 'C:\OpenCode\Kiberkit-Mini\mini\bootstrap\warp.yaml'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $SourceProfile)) { throw ('source profile not found: ' + $SourceProfile) }
$text = [IO.File]::ReadAllText($SourceProfile, [Text.Encoding]::UTF8)
$blocks = [regex]::Matches($text, '(?ms)^- name:.*?(?=^- name:|\z)')
$masque = @($blocks | Where-Object { $_.Value -match '(?m)^\s*type:\s*masque\s*$' })
if ($masque.Count -lt 1) { throw 'no masque proxy in source profile' }
$block = $masque[0].Value.TrimEnd()
$name = ([regex]::Match($block, '(?m)^- name:\s*(.+)$')).Groups[1].Value.Trim()
$name = $name.Trim('"').Trim("'")
if (-not $name) { throw 'masque proxy has no name' }

$yaml = @"
mixed-port: 7890
allow-lan: false
mode: rule
log-level: warning
dns:
  enable: true
  listen: 127.0.0.1:1053
  ipv6: false
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  default-nameserver:
    - 77.88.8.8
  nameserver:
    - https://1.1.1.1/dns-query
    - https://dns.google/dns-query
proxies:
$block
proxy-groups:
  - name: WARP
    type: select
    proxies:
      - "$name"
rules:
  - DOMAIN-SUFFIX,whatsapp.com,WARP
  - DOMAIN-SUFFIX,telegram.org,WARP
  - DOMAIN-SUFFIX,youtube.com,WARP
  - MATCH,DIRECT
"@
$dir = Split-Path $OutPath -Parent
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
[IO.File]::WriteAllText($OutPath, $yaml, (New-Object Text.UTF8Encoding($false)))
'BOOTSTRAP=' + $OutPath
exit 0
