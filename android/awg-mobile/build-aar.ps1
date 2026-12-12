# Builds the AmneziaWG gomobile AAR for Android (arm64 + x86_64 emulator).
$ErrorActionPreference = 'Continue'
$out = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $out | Out-Null
$status = Join-Path $out 'awg-build-status.txt'
"start $(Get-Date -Format o)" | Set-Content $status -Encoding UTF8

try {
    $go = 'C:\Program Files\Go\bin\go.exe'
    $gopath = 'C:\Users\OpenCode-Admin\go'
    $gomobile = Join-Path $gopath 'bin\gomobile.exe'
    "go_exists=$(Test-Path $go) gomobile_exists=$(Test-Path $gomobile)" | Add-Content $status -Encoding UTF8

    Set-Location 'C:\Kiberkit\android\awg-mobile'
    $sdk = 'C:\Program Files (x86)\Android\android-sdk'
    $link = 'C:\AndroidSdk'
    if (-not (Test-Path $link)) { New-Item -ItemType Junction -Path $link -Target $sdk | Out-Null }
    $env:ANDROID_HOME = $link
    $env:ANDROID_NDK_HOME = Join-Path $link 'ndk\29.0.14206865'
    $env:GOPATH = $gopath
    $env:PATH = (Join-Path $gopath 'bin') + ';' + (Split-Path $go -Parent) + ';' + $env:PATH

    & $go get -tool golang.org/x/mobile/cmd/gobind *> (Join-Path $out 'awg-get.log')
    "get_tool=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    & $go mod tidy *> (Join-Path $out 'awg-tidy.log')
    "tidy=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    & $gomobile bind '-target=android/arm64,android/amd64' -androidapi 24 -o (Join-Path $out 'awg.aar') . *> (Join-Path $out 'awg-bind.log')
    "bind=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    $aar = Get-Item (Join-Path $out 'awg.aar') -ErrorAction SilentlyContinue
    "aar=$([bool]$aar) bytes=$(if ($aar) { $aar.Length } else { 0 })" | Add-Content $status -Encoding UTF8
}
catch {
    "fatal=$($_.Exception.Message)" | Add-Content $status -Encoding UTF8
}

'done' | Add-Content $status -Encoding UTF8
