# Builds the Kiberkit solution on the server2025 VM.
# Runs detached from the WinRM trigger and writes C:\Kiberkit\out\build-summary.txt
# when every step has finished.
$ErrorActionPreference = 'Continue'
$root = 'C:\Kiberkit'
$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force $out | Out-Null
Set-Location $root
Remove-Item (Join-Path $out 'build-summary.txt') -Force -ErrorAction SilentlyContinue

$summary = New-Object System.Collections.Generic.List[string]

function Run([string]$name, [string]$cmdline) {
    $log = Join-Path $out "build-$name.log"
    cmd /c "$cmdline > `"$log`" 2>&1"
    $script:summary.Add("$name=$LASTEXITCODE")
}

Run 'core' 'dotnet build src\Kiberkit.Core\Kiberkit.Core.csproj --nologo -v q'
Run 'corewin' 'dotnet build src\Kiberkit.Core.Windows\Kiberkit.Core.Windows.csproj --nologo -v q'
Run 'coreandroid' 'dotnet build src\Kiberkit.Core.Android\Kiberkit.Core.Android.csproj --nologo -v q'
Run 'wpf' 'dotnet build src\Kiberkit.Windows.Wpf\Kiberkit.Windows.Wpf.csproj --nologo -v q'
Run 'admin' 'dotnet build src\Kiberkit.Admin.Wpf\Kiberkit.Admin.Wpf.csproj --nologo -v q'
Run 'maui' 'dotnet build src\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj --nologo -v q'
Run 'tests' 'dotnet build tests\Kiberkit.Tests\Kiberkit.Tests.csproj --nologo -v q'
Run 'unittest' 'dotnet test tests\Kiberkit.Tests\Kiberkit.Tests.csproj --nologo -v q --no-build'

$summary | Set-Content -Path (Join-Path $out 'build-summary.txt') -Encoding UTF8
'DONE' | Add-Content -Path (Join-Path $out 'build-summary.txt') -Encoding UTF8
