<#
.SYNOPSIS
Sync the Kiberkit source tree between this host and the server2025 VM.

.DESCRIPTION
push (default): zip src/tests/docs plus root build files on the host, copy the
single zip over WinRM, expand it under C:\Kiberkit on the VM.
pull: zip C:\Kiberkit\out on the VM and expand it into .\out on the host.

The host is the source of truth. Host has no .NET SDK; all builds run on the VM.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-vm.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-vm.ps1 -Clean
#>
[CmdletBinding()]
param(
    [ValidateSet('push', 'pull')]
    [string]$Direction = 'push',
    [string]$ComputerName = '192.168.1.105',
    [string]$CredentialFile = 'C:\OpenCode\ProxMox\secrets\winrm-cred.xml',
    [string]$RemoteRoot = 'C:\Kiberkit',
    [string[]]$Paths = @('src', 'tests', 'docs', 'android', 'installer'),
    [string[]]$RootFiles = @('Kiberkit.sln', 'Kiberkit.slnx', 'Directory.Build.props', '.gitignore', 'tools/vm-build.ps1', 'tools/vm-wait-boot.ps1', 'tools/vm-install-atd.ps1', 'tools/vm-publish-apk.ps1', 'tools/vm-publish-release.ps1', 'tools/build-mihomo-win.ps1'),
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Push-Location $repo
try {
    if (-not (Test-Path $CredentialFile)) { throw "Credential file not found: $CredentialFile" }
    $cred = Import-Clixml -Path $CredentialFile
    $stage = Join-Path $env:TEMP 'kk-sync'
    New-Item -ItemType Directory -Force $stage | Out-Null
    $zip = Join-Path $stage 'kk-src.zip'
    if (Test-Path $zip) { Remove-Item $zip -Force }

    $session = New-PSSession -ComputerName $ComputerName -Credential $cred -Authentication Negotiate
    try {
        if ($Direction -eq 'push') {
            $items = @()
            foreach ($p in $Paths) { if (Test-Path $p) { $items += (Resolve-Path $p).Path } }
            foreach ($f in $RootFiles) { if (Test-Path $f) { $items += (Resolve-Path $f).Path } }
            if (-not $items) { throw 'Nothing to sync' }

            # Stage a relative-path tree so the VM mirrors the repo layout.
            $stageTree = Join-Path $stage 'tree'
            if (Test-Path $stageTree) { Remove-Item $stageTree -Recurse -Force }
            New-Item -ItemType Directory -Force $stageTree | Out-Null
            foreach ($item in $items) {
                $full = (Resolve-Path $item).Path
                $rel = $full.Substring($repo.Length).TrimStart('\')
                $target = Join-Path $stageTree $rel
                $parent = Split-Path -Parent $target
                if ($parent) { New-Item -ItemType Directory -Force $parent | Out-Null }
                Copy-Item -Path $full -Destination $target -Recurse -Force
            }
            Compress-Archive -Path (Join-Path $stageTree '*') -DestinationPath $zip -Force

            Invoke-Command -Session $session -ScriptBlock {
                param($r) New-Item -ItemType Directory -Force $r | Out-Null
            } -ArgumentList $RemoteRoot
            Copy-Item -Path $zip -Destination "$RemoteRoot\_sync.zip" -ToSession $session -Force

            $result = Invoke-Command -Session $session -ScriptBlock {
                param($r, $clean)
                if ($clean) {
                    foreach ($d in 'src', 'tests') {
                        $path = Join-Path $r $d
                        if (Test-Path $path) { Remove-Item $path -Recurse -Force }
                    }
                }
                Expand-Archive -Path (Join-Path $r '_sync.zip') -DestinationPath $r -Force
                Remove-Item (Join-Path $r '_sync.zip') -Force
                $files = (Get-ChildItem $r -Recurse -File | Measure-Object).Count
                "remote_files=$files"
            } -ArgumentList $RemoteRoot, [bool]$Clean
            $result
            "pushed_mb=$([math]::Round((Get-Item $zip).Length / 1MB, 2)) clean=$([bool]$Clean)"
        } else {
            $remoteZip = Join-Path $RemoteRoot '_pull.zip'
            $result = Invoke-Command -Session $session -ScriptBlock {
                param($r, $z)
                $src = Join-Path $r 'out'
                if (-not (Test-Path $src)) { throw "Remote out dir missing: $src" }
                if (Test-Path $z) { Remove-Item $z -Force }
                Compress-Archive -Path (Join-Path $src '*') -DestinationPath $z -Force
                "remote_zip_bytes=$((Get-Item $z).Length)"
            } -ArgumentList $RemoteRoot, $remoteZip
            $result

            $localOut = Join-Path $repo 'out'
            New-Item -ItemType Directory -Force $localOut | Out-Null
            Copy-Item -Path $remoteZip -Destination $zip -FromSession $session -Force
            Expand-Archive -Path $zip -DestinationPath $localOut -Force
            Invoke-Command -Session $session -ScriptBlock {
                param($z) Remove-Item $z -Force
            } -ArgumentList $remoteZip
            "pulled_to=$localOut mb=$([math]::Round((Get-Item $zip).Length / 1MB, 2))"
        }
    } finally {
        Remove-PSSession $session -ErrorAction SilentlyContinue
    }
} finally {
    Pop-Location
}
