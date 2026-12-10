# test-admin-lib.ps1 - read-only data tests for Kiberkit Admin.
# Uses temporary fixtures; never touches project data or VPS.

$ErrorActionPreference = 'Stop'
$repo = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'admin\bin\admin-lib.ps1')

$tmp = Join-Path $env:TEMP ('kk-admin-test-' + [guid]::NewGuid().ToString('N'))
$failed = 0
function Assert-True([bool]$ok, [string]$name) {
    if ($ok) { 'PASS ' + $name } else { 'FAIL ' + $name; $script:failed++ }
}

try {
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $registry = Join-Path $tmp 'clients.json'
    @'
{
  "schema": 1,
  "clients": [
    { "id": "clientX", "slot": 9, "name": "clientX", "status": "active",
      "wg": { "ip": "10.8.2.9" }, "token": "SECRET-MUST-NOT-LEAK",
      "kit_version": "2.8.1", "last_seen": "2026-12-01T10:00:00Z", "traffic_mb": 1.5 }
  ]
}
'@ | Set-Content -Path $registry -Encoding UTF8
    $clients = @(Get-AdminClients $registry)
    Assert-True ($clients.Count -eq 1) 'one client parsed'
    Assert-True ($clients[0].WgIp -eq '10.8.2.9') 'wg ip parsed'
    Assert-True (-not ($clients[0].PSObject.Properties.Name -contains 'Token')) 'token not exposed'

    $reportsDir = Join-Path $tmp 'reports'
    New-Item -ItemType Directory -Path $reportsDir -Force | Out-Null
    @'
{ "host": "TESTHOST", "client": "clientX", "version": "2.8.1", "kind": "start", "degraded": false }
'@ | Set-Content -Path (Join-Path $reportsDir 'report.json') -Encoding UTF8
    $reports = @(Get-AdminReports $reportsDir)
    Assert-True ($reports.Count -eq 1) 'report parsed'
    Assert-True ($reports[0].Host -eq 'TESTHOST') 'report host parsed'
    Assert-True ($reports[0].Kind -eq 'start') 'report kind parsed'

    $pending = Join-Path $tmp 'requests.json'
    @'
{ "requests": [
  { "id": "req1", "name": "clientNew", "status": "pending" },
  { "id": "req2", "name": "clientOld", "status": "approved" }
] }
'@ | Set-Content -Path $pending -Encoding UTF8
    $requests = @(Get-AdminPending $pending)
    Assert-True ($requests.Count -eq 1) 'pending filtered'
    Assert-True ($requests[0].name -eq 'clientNew') 'pending name parsed'
} catch {
    'FAIL exception: ' + $_.Exception.Message
    $failed++
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failed -gt 0) {
    'ADMIN_LIB_TEST=FAIL failures=' + $failed
    exit 1
}
'ADMIN_LIB_TEST=PASS'
exit 0
