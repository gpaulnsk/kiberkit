# test-profile-v2.ps1 - safe tests for profile v2 and bootstrap contract.
# Uses a temporary Mini root; does not touch runtime data or VPS.

$ErrorActionPreference = 'Stop'
$repo = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'mini\bin\mini-lib.ps1')

$tmp = Join-Path $env:TEMP ('kk-profile-test-' + [guid]::NewGuid().ToString('N'))
$failed = 0

function Assert-True([bool]$ok, [string]$name) {
    if ($ok) { 'PASS ' + $name } else { 'FAIL ' + $name; $script:failed++ }
}

try {
    New-Item -ItemType Directory -Path (Join-Path $tmp 'data') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $tmp 'logs') -Force | Out-Null
    $script:MiniRoot = $tmp

    $bytes = New-Object byte[] 32
    for ($i = 0; $i -lt 32; $i++) { $bytes[$i] = [byte]($i + 1) }
    $key = [Convert]::ToBase64String($bytes)
    Set-Content -Path (Join-Path $tmp 'data\wg-private.key') -Value $key -Encoding ASCII

    $env:KK_FEATURE_PROFILE_V2 = '1'
    $fixture = Join-Path $repo 'shared\fixtures\profile-v2.example.yaml'
    $out = Join-Path $tmp 'runtime-v2.yaml'
    New-MiniRuntimeConfig -ProfilePath $fixture -OutPath $out -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091 -Secret 'test-secret'
    $runtime = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8)
    Assert-True ($runtime.Contains($key)) 'v2 injects local key'
    Assert-True (-not $runtime.Contains('__KK_LOCAL_KEY__')) 'v2 removes placeholder'
    Assert-True ($runtime.Contains('mixed-port: 7891')) 'runtime port override'
    Assert-True ($runtime.Contains('allow-lan: false')) 'runtime disables lan'

    Remove-Item (Join-Path $tmp 'data\wg-private.key') -Force
    $caught = $false
    try { New-MiniRuntimeConfig -ProfilePath $fixture -OutPath $out -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091 -Secret 'test-secret' } catch { $caught = $true }
    Assert-True $caught 'v2 fails without local key'

    Set-Content -Path (Join-Path $tmp 'data\wg-private.key') -Value $key -Encoding ASCII
    $env:KK_FEATURE_PROFILE_V2 = '0'
    $caught = $false
    try { New-MiniRuntimeConfig -ProfilePath $fixture -OutPath $out -ProxyPort 7891 -DnsPort 1054 -ApiPort 9091 -Secret 'test-secret' } catch { $caught = $true }
    Assert-True $caught 'v2 blocked when feature off'

    $legacy = Join-Path $tmp 'legacy.yaml'
    @'
mixed-port: 7890
mode: rule
proxies:
  - name: legacy
    type: wireguard
    private-key: LEGACY_TEST_VALUE
rules:
  - MATCH,DIRECT
'@ | Set-Content -Path $legacy -Encoding ASCII
    $legacyOut = Join-Path $tmp 'runtime-legacy.yaml'
    New-MiniRuntimeConfig -ProfilePath $legacy -OutPath $legacyOut -ProxyPort 7892 -DnsPort 1055 -ApiPort 9092 -Secret 'test-secret'
    $legacyText = [IO.File]::ReadAllText($legacyOut, [Text.Encoding]::UTF8)
    Assert-True ($legacyText.Contains('LEGACY_TEST_VALUE')) 'legacy profile unchanged'
    Assert-True ($legacyText.Contains('mixed-port: 7892')) 'legacy runtime port override'

    $bootstrap = [IO.File]::ReadAllText((Join-Path $repo 'mini\bootstrap\warp.yaml.template'), [Text.Encoding]::UTF8)
    Assert-True ($bootstrap.Contains('type: masque')) 'bootstrap has WARP masque'
    Assert-True ($bootstrap.Contains('MATCH,DIRECT')) 'bootstrap defaults direct'
    Assert-True (-not $bootstrap.Contains('type: wireguard')) 'bootstrap has no VPS wireguard'
    Assert-True (-not $bootstrap.Contains('__KK_LOCAL_KEY__')) 'bootstrap has no local key placeholder'
} catch {
    'FAIL exception: ' + $_.Exception.Message
    $failed++
} finally {
    Remove-Item Env:KK_FEATURE_PROFILE_V2 -ErrorAction SilentlyContinue
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failed -gt 0) {
    'PROFILE_V2_TEST=FAIL failures=' + $failed
    exit 1
}
'PROFILE_V2_TEST=PASS'
exit 0
