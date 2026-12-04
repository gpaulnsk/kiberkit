# ru-lib.ps1 - Russian messages for kit scripts (ASCII only).
# Loads bin\ru.txt (UTF-8): key=text, or "English prefix||Russian prefix",
# or rep*=replace pair. Defines T (key) and RU (prefix/replace translation).
# Dot-source: . (Join-Path $PSScriptRoot 'ru-lib.ps1')

$script:RuText = @{}
$script:RuPairs = @()
$script:RuRepl = @()
$ruFile = Join-Path $PSScriptRoot 'ru.txt'
if (Test-Path $ruFile) {
    foreach ($line in Get-Content $ruFile -Encoding UTF8) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $pair = $line.Split('=', 2)
        $key = $pair[0].Trim()
        $val = $pair[1]
        if ($val.Contains('||')) {
            $parts = $val -split '\|\|', 2
            if ($key -like 'rep*') {
                $script:RuRepl += [pscustomobject]@{ En = $parts[0]; Ru = $parts[1] }
            } else {
                $script:RuPairs += [pscustomobject]@{ En = $parts[0]; Ru = $parts[1] }
            }
            continue
        }
        $script:RuText[$key] = $val
    }
}

function T([string]$key, [string]$fallback) {
    if ($script:RuText.ContainsKey($key) -and $script:RuText[$key]) { return $script:RuText[$key] }
    return $fallback
}

function RU([string]$m) {
    foreach ($p in $script:RuPairs) {
        if ($m -eq $p.En) { return $p.Ru }
        if ($m.StartsWith($p.En)) { $m = $p.Ru + $m.Substring($p.En.Length); break }
    }
    foreach ($r in $script:RuRepl) { $m = $m.Replace($r.En, $r.Ru) }
    return $m
}

try {
    chcp 65001 | Out-Null
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $OutputEncoding = [Text.Encoding]::UTF8
} catch {}
