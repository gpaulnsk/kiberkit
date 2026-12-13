# Builds signed release AAB and APK with the VM-local keystore.
# The password is read from C:\Kiberkit\secrets\keystore.pass and passed
# literally: apksigner in this toolchain does not expand the file: prefix.
$ErrorActionPreference = 'Continue'
$out = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $out | Out-Null
$status = Join-Path $out 'release-build-status.txt'
Remove-Item $status -Force -ErrorAction SilentlyContinue
"start $(Get-Date -Format o)" | Set-Content $status -Encoding UTF8

$project = 'src\Kiberkit.Android.Maui\Kiberkit.Android.Maui.csproj'
$pass = (Get-Content 'C:\Kiberkit\secrets\keystore.pass' -Raw).Trim()
$sign = @(
    '-p:AndroidKeyStore=true',
    '-p:AndroidSigningKeyStore=C:\Kiberkit\secrets\kiberkit-release.keystore',
    '-p:AndroidSigningKeyAlias=kiberkit',
    "-p:AndroidSigningKeyPass=$pass",
    "-p:AndroidSigningStorePass=$pass"
)

Set-Location C:\Kiberkit
dotnet publish $project -f net11.0-android -c Release -p:AndroidPackageFormats=aab --nologo @sign *> (Join-Path $out 'release-aab.log')
$aabExit = $LASTEXITCODE
$aab = Get-ChildItem 'src\Kiberkit.Android.Maui\bin\Release\net11.0-android' -Recurse -Filter '*-Signed.aab' -ErrorAction SilentlyContinue | Select-Object -First 1
"aab_exit=$aabExit aab=$($aab.FullName) bytes=$(if ($aab) { $aab.Length } else { 0 })" | Add-Content $status -Encoding UTF8

Remove-Item 'C:\Kiberkit\src\Kiberkit.Android.Maui\bin\Release\net11.0-android\org.kiberkit.client-Signed.apk' -Force -ErrorAction SilentlyContinue
dotnet publish $project -f net11.0-android -c Release -p:AndroidPackageFormats=apk --nologo @sign *> (Join-Path $out 'release-apk.log')
$apkExit = $LASTEXITCODE
$apk = Get-ChildItem 'src\Kiberkit.Android.Maui\bin\Release\net11.0-android' -Recurse -Filter '*-Signed.apk' -ErrorAction SilentlyContinue | Select-Object -First 1
"apk_exit=$apkExit apk=$($apk.FullName) bytes=$(if ($apk) { $apk.Length } else { 0 })" | Add-Content $status -Encoding UTF8

$apksigner = 'C:\Program Files (x86)\Android\android-sdk\build-tools\36.1.0\apksigner.bat'
if ($apk -and (Test-Path $apksigner)) {
    & $apksigner verify --print-certs $apk.FullName *> (Join-Path $out 'apk-verify.log')
    "apk_verify=$LASTEXITCODE" | Add-Content $status -Encoding UTF8
}

$jarsigner = 'C:\Program Files\Android\openjdk\jdk-21.0.13.1\bin\jarsigner.exe'
if ($aab -and (Test-Path $jarsigner)) {
    & $jarsigner -verify $aab.FullName *> (Join-Path $out 'aab-verify.log')
    "aab_verify=$LASTEXITCODE" | Add-Content $status -Encoding UTF8
}

'done' | Add-Content $status -Encoding UTF8
