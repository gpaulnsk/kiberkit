# kit-retire.ps1 - archive the kit folder and keep the active profile.
# Dot-source from uninstall.ps1; ASCII only.
# Functions touch only the folder passed in -KitRoot (safe to test).

function Get-KitVersion([string]$KitRoot) {
    $vf = Join-Path $KitRoot 'VERSION'
    if (Test-Path $vf) {
        $v = (Get-Content $vf -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($v) { return $v.Trim() }
    }
    return 'unknown'
}

function New-KitArchive([string]$KitRoot, [string]$Product, [string]$Version) {
    if (-not (Test-Path $KitRoot)) { throw "kit folder not found: $KitRoot" }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $name = $Product + '-' + $Version + '-' + $stamp + '.zip'
    $dst = Join-Path $KitRoot $name
    # settings.json is user state (autostart/asked); a restored archive must
    # ask again, so keep it out of the kit backup.
    $settingsFiles = @(
        (Join-Path $KitRoot 'bin\settings.json'),
        (Join-Path $KitRoot 'settings.json')
    )
    $moved = @()
    foreach ($s in $settingsFiles) {
        if (Test-Path $s) {
            $bak = Join-Path $env:TEMP ('kx-settings-' + [guid]::NewGuid().ToString('N') + '.json')
            Move-Item $s $bak -Force -ErrorAction Stop
            $moved += [pscustomobject]@{ Orig = $s; Bak = $bak }
        }
    }
    try {
        $items = @(Get-ChildItem $KitRoot -Force -ErrorAction SilentlyContinue |
            Where-Object {
                $_.FullName -ne $dst -and
                $_.Name -ne 'profiles' -and
                -not ((-not $_.PSIsContainer) -and ($_.Extension -eq '.zip'))
            })
        if (-not $items.Count) { throw 'kit folder is empty' }
        Compress-Archive -Path $items.FullName -DestinationPath $dst `
            -CompressionLevel Fastest -Force -ErrorAction Stop
    } finally {
        foreach ($m in $moved) {
            if (Test-Path $m.Bak) {
                Move-Item $m.Bak $m.Orig -Force -ErrorAction SilentlyContinue
            }
        }
    }
    return $dst
}

function Save-KitProfile([string]$KitRoot, [string]$ProfileDir) {
    if (-not $ProfileDir) { return $null }
    $srcDir = Join-Path $ProfileDir 'profiles'
    if (-not (Test-Path $srcDir)) { return $null }
    $src = Get-ChildItem $srcDir -Filter '*.yaml' -File -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $src) { return $null }
    $keep = Join-Path $KitRoot 'profiles'
    if (Test-Path $keep) {
        Remove-Item $keep -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $keep -Force | Out-Null
    $name = Split-Path $ProfileDir -Leaf
    if (-not $name) { $name = 'profile' }
    $stage = Join-Path $env:TEMP ('kx-profile-' + [guid]::NewGuid().ToString('N'))
    try {
        $dir = Join-Path $stage $name
        New-Item -ItemType Directory -Path (Join-Path $dir 'profiles') -Force | Out-Null
        Copy-Item $src.FullName (Join-Path $dir 'profiles') -Force -ErrorAction Stop
        $zip = Join-Path $keep ($name + '.zip')
        Compress-Archive -Path $dir -DestinationPath $zip -Force -ErrorAction Stop
    } finally {
        Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    return $keep
}

function Remove-KitContents([string]$KitRoot, [string]$Archive, [string]$KeepDir) {
    if (-not (Test-Path $KitRoot)) { return @() }
    $keep = @()
    if ($Archive) { $keep += $Archive }
    if ($KeepDir) { $keep += $KeepDir }
    for ($i = 0; $i -lt 3; $i++) {
        $left = @(Get-ChildItem $KitRoot -Force -ErrorAction SilentlyContinue |
            Where-Object { $keep -notcontains $_.FullName })
        if (-not $left.Count) { break }
        foreach ($item in $left) {
            Remove-Item $item.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 400
    }
    return @(Get-ChildItem $KitRoot -Force -ErrorAction SilentlyContinue |
        Where-Object { $keep -notcontains $_.FullName } | ForEach-Object { $_.Name })
}
