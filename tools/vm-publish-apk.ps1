# Publishes the MAUI Android APK on the Windows VM.
# Writes C:\Kiberkit\out\apk-publish.txt with the artifact path when finished.
$ErrorActionPreference = 'Continue'
Set-Location C:\Kiberkit
$out = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $out | Out-Null
Remove-Item (Join-Path $out 'apk-publish.txt') -Force -ErrorAction SilentlyContinue

dotnet publish src\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj `
    -f net11.0-android -c Release -p:AndroidPackageFormats=apk --nologo *> (Join-Path $out 'apk-publish.log')

$apk = Get-ChildItem 'C:\Kiberkit\src\Kiberkit.Android.Maui\bin\Release\net11.0-android' `
    -Recurse -Filter '*-Signed.apk' -ErrorAction SilentlyContinue | Select-Object -First 1

$line = "exit=$LASTEXITCODE apk=$($apk.FullName) bytes=$(if ($apk) { $apk.Length } else { 0 })"
$line | Set-Content (Join-Path $out 'apk-publish.txt') -Encoding UTF8
