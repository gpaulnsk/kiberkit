# make_field_kit.ps1 - build the field USB set for one client.
#
# Produces:
#   <Out>\project\            git clone of this repo, branch field/clientN-<date>
#   <Out>\kit\                kiberkit program + scripts + ONLY this client's config
#   <Out>\profile\clientN\    copy of the client profile (for restore)
#   <Out>\rules\base.yaml     routing rules (the thing edited in the field)
#   <Out>\reports\ patches\   diagnostics and offline patches
#   <Out>\field.ps1 collect.ps1 bring_back.ps1 README-FIELD.txt
#
# ASCII only (PowerShell 5.1).

param(
    [Parameter(Mandatory = $true)][int]$Client,
    [string]$Out = 'E:\kiber-field',
    [string]$Root = ''
)

if (-not $Root) { $Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent }

$ErrorActionPreference = 'Stop'
$name = "client$Client"
$src = Join-Path $Root "kiberkit\configs\$name"
if (-not (Test-Path $src)) { throw "no profile: $src" }

if (Test-Path $Out) {
    Write-Host ("removing existing field set: {0}" -f $Out)
    Remove-Item $Out -Recurse -Force
}
New-Item -ItemType Directory -Path $Out -Force | Out-Null

# 1. project clone on a field branch
$branch = "field/$name-" + (Get-Date -Format 'yyyyMMdd')
$project = Join-Path $Out 'project'
& git clone --quiet --no-hardlinks $Root $project
if ($LASTEXITCODE -ne 0) { throw 'git clone failed' }
Push-Location $project
& git checkout --quiet -b $branch
Pop-Location
Write-Host ("project: {0} (branch {1})" -f $project, $branch)

# 2. kit with a single client config
$kit = Join-Path $Out 'kit'
New-Item -ItemType Directory -Path $kit -Force | Out-Null
Copy-Item (Join-Path $Root 'kiberkit\*') -Destination $kit -Recurse -Force
Get-ChildItem (Join-Path $kit 'configs') -Directory | Where-Object { $_.Name -ne $name } |
    Remove-Item -Recurse -Force
Write-Host ("kit: {0} (configs: {1})" -f $kit, $name)

# 3. profile copy + rules
$profile = Join-Path $Out ("profile\" + $name)
New-Item -ItemType Directory -Path $profile -Force | Out-Null
Copy-Item (Join-Path $src '*') -Destination $profile -Recurse -Force
New-Item -ItemType Directory -Path (Join-Path $Out 'rules') -Force | Out-Null
Copy-Item (Join-Path $Root 'rules\base.yaml') -Destination (Join-Path $Out 'rules\base.yaml') -Force
New-Item -ItemType Directory -Path (Join-Path $Out 'reports') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $Out 'patches') -Force | Out-Null

# 4. field scripts (copied from tools\field)
foreach ($f in 'field.ps1', 'collect.ps1', 'bring_back.ps1', 'preflight.ps1') {
    $from = Join-Path $Root ("tools\field\" + $f)
    if (Test-Path $from) { Copy-Item $from -Destination $Out -Force }
}

# 5. short instructions
$guide = Join-Path $Root 'docs\CLIENT-GUIDE-RU.md'
if (Test-Path $guide) { Copy-Item $guide -Destination (Join-Path $Out 'CLIENT-GUIDE.md') -Force }

@"
FIELD SET for $name

ГЛАВНОЕ: откройте CLIENT-GUIDE.md - там пошаговая инструкция для человека.

Кратко:
1. Запустить field.ps1 от адКиберкитстратора (кит без админа не работает).
2. Работать в project\ (OpenCode CLI/TUI); правила - rules\base.yaml.
3. Применить правило:  python tools\build_profiles.py --write
                        powershell -File tools\promote_profiles.ps1
4. Собрать диагностику: powershell -File collect.ps1
5. Вернуть домой:       powershell -File bring_back.ps1   (или -Offline)
6. Очистить флешку:     powershell -File bring_back.ps1 -Clean
"@ | Set-Content -Path (Join-Path $Out 'README-FIELD.txt') -Encoding utf8

$size = [math]::Round((Get-ChildItem $Out -Recurse -File | Measure-Object Length -Sum).Sum / 1MB, 1)
Write-Host ("field set ready: {0} ({1} MB), branch {2}" -f $Out, $size, $branch)
