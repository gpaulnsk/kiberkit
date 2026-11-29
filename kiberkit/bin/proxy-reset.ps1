# proxy-reset.ps1 - clear the kit's system proxy after uninstall. ASCII only.
# The app normally restores the proxy on exit; the uninstaller force-kills it,
# so this helper removes the leftover 127.0.0.1:7890 proxy.

function Reset-ProxyKey([string]$Key) {
    $changed = $false
    try {
        $p = Get-ItemProperty -Path $Key -ErrorAction SilentlyContinue
        if ($p) {
            $server = [string]$p.ProxyServer
            $auto = [string]$p.AutoConfigURL
            if ($server -match '127\.0\.0\.1:7890|localhost:7890') {
                Set-ItemProperty -Path $Key -Name ProxyEnable -Value 0 -Type DWord -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $Key -Name ProxyServer -ErrorAction SilentlyContinue
                $changed = $true
            }
            if ($auto -match '127\.0\.0\.1|localhost') {
                Remove-ItemProperty -Path $Key -Name AutoConfigURL -ErrorAction SilentlyContinue
                $changed = $true
            }
        }
    } catch {}
    return $changed
}

function Reset-SystemProxy {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $changed = Reset-ProxyKey $key

    # WinHTTP proxy: reset only if it points to the kit port.
    try {
        $wh = (& netsh.exe winhttp show proxy 2>&1 | Out-String)
        if ($wh -match '127\.0\.0\.1:7890|localhost:7890') {
            & netsh.exe winhttp reset proxy | Out-Null
            $changed = $true
        }
    } catch {}

    # User-level proxy environment variables, if the kit set them.
    foreach ($n in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY')) {
        try {
            $v = [Environment]::GetEnvironmentVariable($n, 'User')
            if ($v -match '127\.0\.0\.1:7890|localhost:7890') {
                [Environment]::SetEnvironmentVariable($n, $null, 'User')
                $changed = $true
            }
        } catch {}
    }

    if ($changed) {
        try {
            $sig = '[DllImport("wininet.dll", SetLastError = true, CharSet = CharSet.Auto)] public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);'
            $t = Add-Type -MemberDefinition $sig -Name WinInetRefresh -Namespace KxUninstall -PassThru
            [void]$t::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
            [void]$t::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
        } catch {}
    }
    return $changed
}
