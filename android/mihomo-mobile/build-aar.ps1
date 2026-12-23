# Builds the mihomo gomobile AAR for Android (arm64 + x86_64 emulator).
$ErrorActionPreference = 'Continue'
$out = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $out | Out-Null
$status = Join-Path $out 'mihomo-build-status.txt'
"start $(Get-Date -Format o)" | Set-Content $status -Encoding UTF8

try {
    $go = 'C:\Program Files\Go\bin\go.exe'
    $gopath = 'C:\Users\OpenCode-Admin\go'
    $gomobile = Join-Path $gopath 'bin\gomobile.exe'

    Set-Location 'C:\Kiberkit\android\mihomo-mobile'
    $env:ANDROID_HOME = 'C:\AndroidSdk'
    $env:ANDROID_NDK_HOME = 'C:\AndroidSdk\ndk\29.0.14206865'
    $env:GOPATH = $gopath
    $env:PATH = (Join-Path $gopath 'bin') + ';' + (Split-Path $go -Parent) + ';' + $env:PATH

    # Patch mihomo: VpnService owns per-app routing, packages.xml is unreadable.
    $src = 'C:\Kiberkit\mihomo-src'
    $mod = Join-Path $gopath 'pkg\mod\github.com\metacubex\mihomo@v1.19.34'
    if (Test-Path $src) { Remove-Item $src -Recurse -Force }
    Copy-Item $mod $src -Recurse -Force
    Get-ChildItem $src -Recurse -File | ForEach-Object { if ($_.IsReadOnly) { $_.IsReadOnly = $false } }
    $file = Join-Path $src 'listener\sing_tun\server_android.go'
    $text = Get-Content $file -Raw
    $pattern = '(?s)func \(l \*Listener\) buildAndroidRules\(tunOptions \*tun\.Options\) error \{.*?\n\}'
    $stub = "func (l *Listener) buildAndroidRules(tunOptions *tun.Options) error {`r`n`t// Kiberkit: VpnService owns app routing; packages.xml is unreadable.`r`n`treturn nil`r`n}"
    $patched = [regex]::Replace($text, $pattern, $stub)
    if ($patched -eq $text) { throw 'mihomo patch did not apply' }
    [IO.File]::WriteAllText($file, $patched, (New-Object Text.UTF8Encoding($false)))

    # Kiberkit: rebind WireGuard outbound sockets after Android network changes (mihomo#3522).
    $wgFile = Join-Path $src 'adapter\outbound\wireguard.go'
    $wgText = Get-Content $wgFile -Raw
    $ifaceOld = "type wireguardGoDevice interface {`n`tClose()`n`tIpcSet(uapiConf string) error`n}"
    $ifaceNew = "type wireguardGoDevice interface {`n`tClose()`n`tIpcSet(uapiConf string) error`n`tBindUpdate() error`n`tSendKeepalivesToPeersWithCurrentKeypair()`n}"
    if (-not $wgText.Contains($ifaceOld)) {
        $ifaceOld = $ifaceOld.Replace("`n", "`r`n")
        $ifaceNew = $ifaceNew.Replace("`n", "`r`n")
    }
    if (-not $wgText.Contains($ifaceOld)) { throw 'wireguard interface patch anchor not found' }
    $wgText = $wgText.Replace($ifaceOld, $ifaceNew)
    $rebind = @'

// Rebind recreates the outer UDP socket on the current default interface and
// nudges an active session with a keepalive. Kiberkit patch for mihomo#3522.
func (w *WireGuard) Rebind() {
	if !w.initOk.Load() {
		return
	}
	w.deviceMutex.Lock()
	defer w.deviceMutex.Unlock()
	if w.device == nil {
		return
	}
	if err := w.device.BindUpdate(); err != nil {
		log.Warnln("[WG](%s) Rebind failed: %s", w.option.Name, err)
		return
	}
	w.device.SendKeepalivesToPeersWithCurrentKeypair()
}
'@
    [IO.File]::WriteAllText($wgFile, $wgText + $rebind.Replace("`r`n", "`n"), (New-Object Text.UTF8Encoding($false)))
    'patched' | Add-Content $status -Encoding UTF8
    'wg-rebind' | Add-Content $status -Encoding UTF8

    & $go get -tool golang.org/x/mobile/cmd/gobind *> (Join-Path $out 'mihomo-get.log')
    "get_tool=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    & $go mod tidy *> (Join-Path $out 'mihomo-tidy.log')
    "tidy=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    & $gomobile bind '-target=android/arm64,android/amd64' -androidapi 24 -tags with_gvisor -o (Join-Path $out 'mihomo.aar') . *> (Join-Path $out 'mihomo-bind.log')
    "bind=$LASTEXITCODE" | Add-Content $status -Encoding UTF8

    $aar = Get-Item (Join-Path $out 'mihomo.aar') -ErrorAction SilentlyContinue
    "aar=$([bool]$aar) bytes=$(if ($aar) { $aar.Length } else { 0 })" | Add-Content $status -Encoding UTF8
}
catch {
    "fatal=$($_.Exception.Message)" | Add-Content $status -Encoding UTF8
}

'done' | Add-Content $status -Encoding UTF8
