# test-mini-proxy.ps1 - safe unit test for Mini system proxy backup/restore.
# Uses a temporary folder and a test registry key; never touches the real
# HKCU Internet Settings values. ASCII only.

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path $env:TEMP ('mini-proxy-test-' + [guid]::NewGuid().ToString('N'))
$testKey = 'HKCU:\Software\KiberkitMiniTest\Internet Settings'
$failed = 0

function Assert-True([bool]$ok, [string]$name) {
    if ($ok) {
        'PASS ' + $name
    } else {
        'FAIL ' + $name
        $script:failed++
    }
}

try {
    New-Item -ItemType Directory -Path (Join-Path $tmp 'bin') -Force | Out-Null
    Copy-Item (Join-Path $repo 'mini\bin\mini-lib.ps1') (Join-Path $tmp 'bin\mini-lib.ps1') -Force
    . (Join-Path $tmp 'bin\mini-lib.ps1')
    $script:InternetSettingsKey = $testKey

    if (Test-Path $testKey) { Remove-Item $testKey -Recurse -Force }
    New-Item -Path $testKey -Force | Out-Null
    $backup = Join-Path $tmp 'data\proxy-backup.json'
    $port = 7899

    # 1. Original state: direct (proxy off). Set then restore.
    Set-ItemProperty -Path $testKey -Name ProxyEnable -Value 0 -Type DWord
    Remove-ItemProperty -Path $testKey -Name ProxyServer -ErrorAction SilentlyContinue
    Set-MiniSystemProxy $port
    $cur = Get-ItemProperty -Path $testKey
    Assert-True ([int]$cur.ProxyEnable -eq 1) 'set enables proxy'
    Assert-True ([string]$cur.ProxyServer -eq ('127.0.0.1:' + $port)) 'set points to Mini'
    Assert-True (Test-Path $backup) 'set creates backup'
    $r = Restore-MiniSystemProxyDown $port
    $cur = Get-ItemProperty -Path $testKey
    Assert-True ([bool]$r) 'restore reports change'
    Assert-True ([int]$cur.ProxyEnable -eq 0) 'restore returns proxy off'
    Assert-True (-not [string]$cur.ProxyServer) 'restore removes server'
    Assert-True (-not (Test-Path $backup)) 'restore removes backup'

    # 2. Original state: custom proxy. Set then restore it exactly.
    Set-ItemProperty -Path $testKey -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $testKey -Name ProxyServer -Value '127.0.0.1:8080'
    Set-MiniSystemProxy $port
    $r = Restore-MiniSystemProxyDown $port
    $cur = Get-ItemProperty -Path $testKey
    Assert-True ([bool]$r) 'custom restore reports change'
    Assert-True ([int]$cur.ProxyEnable -eq 1) 'custom proxy stays on'
    Assert-True ([string]$cur.ProxyServer -eq '127.0.0.1:8080') 'custom proxy server restored'

    # 3. Dead proxy without backup: clear it so direct internet works.
    Remove-Item $backup -Force -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $testKey -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $testKey -Name ProxyServer -Value ('127.0.0.1:' + $port)
    $r = Restore-MiniSystemProxyDown $port
    $cur = Get-ItemProperty -Path $testKey
    Assert-True ([bool]$r) 'dead proxy cleared'
    Assert-True ([int]$cur.ProxyEnable -eq 0) 'dead proxy disabled'
    Assert-True (-not [string]$cur.ProxyServer) 'dead proxy server removed'

    # 4. Foreign proxy is never touched.
    Set-ItemProperty -Path $testKey -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $testKey -Name ProxyServer -Value '127.0.0.1:8080'
    $r = Restore-MiniSystemProxyDown $port
    $cur = Get-ItemProperty -Path $testKey
    Assert-True (-not [bool]$r) 'foreign proxy not restored'
    Assert-True ([string]$cur.ProxyServer -eq '127.0.0.1:8080') 'foreign proxy kept'

    # 5. A live listener on the port means the proxy is not dead.
    Set-ItemProperty -Path $testKey -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $testKey -Name ProxyServer -Value '127.0.0.1:7898'
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 7898)
    $listener.Start()
    try {
        $r = Restore-MiniSystemProxyDown 7898
        Assert-True (-not [bool]$r) 'live proxy is not cleared'
    } finally {
        $listener.Stop()
    }
} catch {
    'FAIL exception: ' + $_.Exception.Message
    $failed++
} finally {
    if (Test-Path $testKey) { Remove-Item $testKey -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failed -gt 0) {
    'PROXY_TEST=FAIL failures=' + $failed
    exit 1
}
'PROXY_TEST=PASS'
exit 0
