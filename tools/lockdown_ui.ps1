# Lock down KiberportalX settings + minimize dashboard UI.
#  1) pin mode=rule, current profile, disable auto-update (stay on 2.0.1)
#  2) trim dashboard widgets to a minimal safe set (all 3 lists)
#  3) keep only the active profile (move old yamls out of the selector)
#  4) same for kiberkit (kit shared_preferences + kit profiles)
#  5) copy ruleset cache into the kit (offline-safe rules for clients)
# ASCII-only code (PS 5.1 + Cyrillic = broken files).
$ErrorActionPreference = "Stop"

$KEEP_DESK = @("portalDpi","portalConnect","startButton","networkSpeed","systemProxyButton","connectionStatusCard")
$KEEP_MOB  = @("portalDpi","portalConnect","startButton","networkSpeed","connectionStatusCard")
$ACTIVE    = "1791922948349"
$OLD       = @("1788411573381","1791869125496","1791869882024","1791870991649")

$cfgPath  = "C:\Users\Paul2\AppData\Roaming\KiberportalX\config.json"
$spPath   = "C:\Users\Paul2\AppData\Roaming\kiberportal\KiberportalX\shared_preferences.json"
$profDir  = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles"
$disDir   = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles-disabled"
$kitSp    = "C:\Temp\!Test opencode\kiberkit\kit\shared_preferences.json"
$kitProf  = "C:\Temp\!Test opencode\kiberkit\kit\profiles"
$kitDis   = "C:\Temp\!Test opencode\kiberkit\kit\profiles-disabled"
$rulesSrc = "C:\Users\Paul2\AppData\Roaming\KiberportalX\profiles\providers\$ACTIVE\rules"
$rulesDst = "$kitProf\providers\$ACTIVE\rules"
$bak      = "C:\Temp\!Test opencode\settings-backup-1410"

$utf8 = New-Object System.Text.UTF8Encoding($false)

# 0) stop GUI first so it cannot rewrite settings while we edit.
#    Tunnel keeps running (core is a child of the helper service).
Stop-Process -Name KiberportalX -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
Write-Host "GUI stopped (core/tunnel untouched)"

New-Item -ItemType Directory -Force -Path $bak, $disDir, $kitDis | Out-Null
Copy-Item $cfgPath  "$bak\config.json"                -Force
Copy-Item $spPath   "$bak\shared_preferences.json"    -Force
Copy-Item $kitSp    "$bak\kit-shared_preferences.json" -Force
Write-Host "BACKUP: $bak"

function Fix-AppSetting($cfg) {
    $as = $cfg.appSetting
    Write-Host ("  widgets before: desk={0} mob={1} gen={2}; profiles={3}" -f `
        $as.desktopDashboardWidgets.Count, $as.mobileDashboardWidgets.Count, `
        $as.dashboardWidgets.Count, $cfg.profiles.Count)
    if ($as.PSObject.Properties['dashboardWidgets'])         { $as.dashboardWidgets = $KEEP_DESK }
    if ($as.PSObject.Properties['desktopDashboardWidgets'])  { $as.desktopDashboardWidgets = $KEEP_DESK }
    if ($as.PSObject.Properties['mobileDashboardWidgets'])   { $as.mobileDashboardWidgets = $KEEP_MOB }
    if ($as.PSObject.Properties['autoCheckUpdate'])          { $as.autoCheckUpdate = $false }
    if ($cfg.patchClashConfig)                               { $cfg.patchClashConfig.mode = "rule" }
    $act = @($cfg.profiles | Where-Object { $_.id -eq $ACTIVE })
    if ($act.Count -eq 0) { throw "active profile entry not found" }
    $act[0].autoUpdate = $false
    $cfg.profiles = @($act[0])
    $cfg.currentProfileId = $ACTIVE
    Write-Host ("  widgets after:  desk={0} mob={1} gen={2}; profiles={3}; mode={4}; autoCheckUpdate={5}" -f `
        $cfg.appSetting.desktopDashboardWidgets.Count, $cfg.appSetting.mobileDashboardWidgets.Count, `
        $cfg.appSetting.dashboardWidgets.Count, $cfg.profiles.Count, `
        $cfg.patchClashConfig.mode, $cfg.appSetting.autoCheckUpdate)
    return $cfg
}

# 1) config.json
Write-Host "--- config.json"
$cfg = Fix-AppSetting ([IO.File]::ReadAllText($cfgPath, $utf8) | ConvertFrom-Json)
[IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Compress -Depth 50), $utf8)

# 2) shared_preferences.json (user, authoritative Flutter store)
Write-Host "--- shared_preferences.json (user)"
$sp = [IO.File]::ReadAllText($spPath, $utf8) | ConvertFrom-Json
$inner = Fix-AppSetting ($sp.'flutter.config' | ConvertFrom-Json)
$sp.'flutter.config' = $inner | ConvertTo-Json -Compress -Depth 50
[IO.File]::WriteAllText($spPath, ($sp | ConvertTo-Json -Compress -Depth 10), $utf8)

# 3) kit shared_preferences.json + safe window geometry for client screens
Write-Host "--- kit shared_preferences.json"
$ks = [IO.File]::ReadAllText($kitSp, $utf8) | ConvertFrom-Json
$kin = Fix-AppSetting ($ks.'flutter.config' | ConvertFrom-Json)
$kin.windowProps.width  = 800
$kin.windowProps.height = 700
$kin.windowProps.left   = 50
$kin.windowProps.top    = 20
$ks.'flutter.config' = $kin | ConvertTo-Json -Compress -Depth 50
[IO.File]::WriteAllText($kitSp, ($ks | ConvertTo-Json -Compress -Depth 10), $utf8)
Write-Host ("  kit windowProps -> {0}x{1} @ {2},{3}" -f $kin.windowProps.width, $kin.windowProps.height, $kin.windowProps.left, $kin.windowProps.top)

# 4) move old profiles out of the selector (user + kit)
Write-Host "--- moving old profiles out"
foreach ($id in $OLD) {
    $s = Join-Path $profDir "$id.yaml"
    if (Test-Path $s) { Move-Item $s (Join-Path $disDir "$id.yaml") -Force; Write-Host "  user: $id.yaml -> profiles-disabled" }
    $k = Join-Path $kitProf "$id.yaml"
    if (Test-Path $k) { Move-Item $k (Join-Path $kitDis "$id.yaml") -Force; Write-Host "  kit : $id.yaml -> profiles-disabled" }
}

# 4b) move ruleset caches of old profiles too (some builds re-scan providers dir)
foreach ($id in $OLD) {
    $p = Join-Path $profDir "providers\$id"
    if (Test-Path $p) { Move-Item $p (Join-Path $disDir "providers-$id") -Force; Write-Host "  providers cache: $id -> profiles-disabled" }
}

# 5) ruleset cache into the kit
Write-Host "--- kit rules cache"
if (Test-Path $rulesSrc) {
    New-Item -ItemType Directory -Force -Path $rulesDst | Out-Null
    Copy-Item (Join-Path $rulesSrc "*") $rulesDst -Force
    $files = Get-ChildItem $rulesDst -File
    $mb = [math]::Round((($files | Measure-Object Length -Sum).Sum / 1MB), 2)
    Write-Host ("  copied {0} ruleset files, {1} MB" -f $files.Count, $mb)
} else {
    Write-Host "  SKIP: rules source not found: $rulesSrc"
}

Write-Host "DONE"
