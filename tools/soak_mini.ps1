param(
  [int]$DurationMin = 30,
  [int]$ProxyPort = 7891,
  [int]$ApiPort = 9091,
  [int]$DnsPort = 1054
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'poc\bin\mihomo-windows-amd64-compatible.exe'
$data = Join-Path $root 'poc\data'
$cfg = Join-Path $data 'config.yaml'
$outDir = Join-Path $root 'poc\soak'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$inv = [Globalization.CultureInfo]::InvariantCulture
$runLog = Join-Path $outDir 'soak.run.log'

function Log([string]$msg) {
  $line = '[' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '] ' + $msg
  Write-Host $line
  Add-Content -Path $runLog -Value $line -Encoding ASCII
}

function Fmt([double]$v, [string]$fmt) {
  return $v.ToString($fmt, $inv)
}

function Get-P95($vals) {
  if (-not $vals -or @($vals).Count -eq 0) { return $null }
  $sorted = @($vals | Sort-Object)
  $idx = [int][math]::Floor(0.95 * ($sorted.Count - 1))
  return $sorted[$idx]
}

# inherited NO_PROXY must not bypass our explicit proxy
$env:NO_PROXY = ''
$env:no_proxy = ''

$secret = 'poc'
$sl = Select-String -Path $cfg -Pattern '^secret:\s*(\S+)' -Encoding UTF8 | Select-Object -First 1
if ($sl) { $secret = $sl.Matches[0].Groups[1].Value.Trim() }
$headers = @{ Authorization = 'Bearer ' + $secret }
$apiBase = 'http://127.0.0.1:' + $ApiPort
$proxyUrl = 'http://127.0.0.1:' + $ProxyPort

$outLog = Join-Path $outDir 'mihomo.out.log'
$errLog = Join-Path $outDir 'mihomo.err.log'
$csv = Join-Path $outDir 'soak.samples.csv'
$speedCsv = Join-Path $outDir 'soak.speed.csv'
$traceCsv = Join-Path $outDir 'soak.trace.csv'

foreach ($f in @($outLog, $errLog, $csv, $speedCsv, $traceCsv)) {
  if (Test-Path $f) { Remove-Item $f -Force }
}

$proc = $null
$exitCode = 1

try {
  $busy = @()
  foreach ($p in @($ProxyPort, $ApiPort, $DnsPort)) {
    $c = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue
    if ($c) { $busy += ($p.ToString() + ' pid=' + $c[0].OwningProcess) }
  }
  if ($busy.Count -gt 0) {
    Log ('FAIL ports busy: ' + ($busy -join ', '))
    $exitCode = 2
    return
  }

  $proc = Start-Process -FilePath $exe -ArgumentList @('-d', $data, '-f', $cfg) -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru -WindowStyle Hidden
  Log ('started mihomo pid=' + $proc.Id + ' data=' + $data)

  $version = $null
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 90) {
    if (-not (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)) { break }
    try {
      $version = Invoke-RestMethod -Uri ($apiBase + '/version') -Headers $headers -TimeoutSec 3
      break
    } catch {
      Start-Sleep -Milliseconds 700
    }
  }
  if (-not $version) {
    Log 'FAIL mihomo API did not come up'
    if (Test-Path $errLog) { Get-Content $errLog -Tail 30 | ForEach-Object { Log ('err: ' + $_) } }
    if (Test-Path $outLog) { Get-Content $outLog -Tail 30 | ForEach-Object { Log ('out: ' + $_) } }
    $exitCode = 3
    return
  }
  Log ('mihomo version: ' + $version)

  Set-Content -Path $csv -Value 'ts;sample;api_ok;api_ms;curl_exit;http_code;time_s;size;ws_mb;dns_ok;url' -Encoding ASCII
  Set-Content -Path $speedCsv -Value 'ts;http_code;time_s;speed_download;mbps' -Encoding ASCII
  Set-Content -Path $traceCsv -Value 'ts;warp;ip;colo' -Encoding ASCII

  $samples = New-Object System.Collections.ArrayList
  $speeds = New-Object System.Collections.ArrayList
  $start = Get-Date
  $deadline = $start.AddMinutes($DurationMin)
  $i = 0
  $crash = $false

  while ((Get-Date) -lt $deadline) {
    $i++
    $ts = (Get-Date).ToString('o', $inv)

    if (-not (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)) {
      $crash = $true
      Log ('CRASH mihomo pid=' + $proc.Id + ' at sample ' + $i)
      break
    }

    $apiOk = 0
    $apiMs = ''
    try {
      $sw = [Diagnostics.Stopwatch]::StartNew()
      $null = Invoke-RestMethod -Uri ($apiBase + '/version') -Headers $headers -TimeoutSec 5
      $sw.Stop()
      $apiOk = 1
      $apiMs = [int]$sw.ElapsedMilliseconds
    } catch { }

    # NOTE: /memory is a streaming endpoint; Invoke-RestMethod never returns.
    # Process working set is used instead.
    $wsS = ''
    try {
      $pobj = Get-Process -Id $proc.Id -ErrorAction Stop
      $wsS = Fmt ([double]$pobj.WorkingSet64 / 1MB) '0.0'
    } catch { }

    $url = 'https://www.gstatic.com/generate_204'
    if ($i % 3 -eq 0) { $url = 'https://www.youtube.com/' }
    if ($i % 5 -eq 0) { $url = 'https://dzen.ru/' }

    $r = & curl.exe -sS -L --max-time 25 --connect-timeout 10 --proxy $proxyUrl -o NUL -w '%{http_code};%{time_total};%{size_download}' $url 2>$null
    $ce = $LASTEXITCODE
    $parts = @()
    if ($r) { $parts = ([string]$r).Trim().Split(';') }
    $code = ''
    $time = ''
    $size = ''
    if ($parts.Count -ge 3) {
      $code = $parts[0]
      $time = $parts[1]
      $size = $parts[2]
    }

    $dnsOk = ''
    if ($i % 5 -eq 1) {
      $dl = Get-NetTCPConnection -LocalPort $DnsPort -State Listen -ErrorAction SilentlyContinue
      if ($dl) { $dnsOk = 1 } else { $dnsOk = 0 }
    }

    $okCode = $false
    if ($code -ne '') {
      $ci = 0
      if ([int]::TryParse($code, [ref]$ci)) {
        if ($ci -ge 200 -and $ci -lt 400) { $okCode = $true }
      }
    }

    $obj = [pscustomobject]@{
      ts = $ts; sample = $i; api_ok = $apiOk; api_ms = $apiMs; curl_exit = $ce
      http_code = $code; time_s = $time; size = $size
      ws_mb = $wsS; dns_ok = $dnsOk; url = $url; ok = $okCode
    }
    $samples.Add($obj) | Out-Null
    Add-Content -Path $csv -Value (@($ts, $i, $apiOk, $apiMs, $ce, $code, $time, $size, $wsS, $dnsOk, $url) -join ';') -Encoding ASCII

    if (($i % 5) -eq 0 -or $i -eq 1) {
      Log ('sample ' + $i + ' api=' + $apiOk + ' code=' + $code + ' t=' + $time + 's ws=' + $wsS + 'MB')
    }

    if ($i -eq 1 -or ($i % 30) -eq 0) {
      $sr = & curl.exe -sS -L --max-time 120 --proxy $proxyUrl -o NUL -w '%{http_code};%{time_total};%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=10000000' 2>$null
      $sp = @()
      if ($sr) { $sp = ([string]$sr).Trim().Split(';') }
      if ($sp.Count -ge 3) {
        $mbps = [double]::Parse($sp[2], $inv) / 1MB
        $mbpsS = Fmt $mbps '0.00'
        Add-Content -Path $speedCsv -Value (@($ts, $sp[0], $sp[1], $sp[2], $mbpsS) -join ';') -Encoding ASCII
        $speeds.Add([pscustomobject]@{ ts = $ts; mbps = $mbps; mbpsS = $mbpsS }) | Out-Null
        Log ('speed sample: ' + $mbpsS + ' MB/s (code ' + $sp[0] + ', ' + $sp[1] + 's)')
      } else {
        Log 'speed sample FAILED'
      }

      $tr = & curl.exe -sS --max-time 20 --proxy $proxyUrl 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null
      $warp = ''
      $ip = ''
      $colo = ''
      foreach ($ln in @($tr)) {
        if ($ln -match '^warp=(.*)$') { $warp = $Matches[1] }
        elseif ($ln -match '^ip=(.*)$') { $ip = $Matches[1] }
        elseif ($ln -match '^colo=(.*)$') { $colo = $Matches[1] }
      }
      Add-Content -Path $traceCsv -Value (@($ts, $warp, $ip, $colo) -join ';') -Encoding ASCII
      Log ('trace: warp=' + $warp + ' ip=' + $ip + ' colo=' + $colo)
    }

    Start-Sleep -Seconds 20
  }

  $end = Get-Date
  $alive = $null -ne (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)

  $n = $samples.Count
  $apiOkCount = @($samples | Where-Object { $_.api_ok -eq 1 }).Count
  $probeOk = @($samples | Where-Object { $_.ok }).Count

  $lat = @()
  foreach ($s in $samples) {
    if ($s.time_s -ne '') {
      try { $lat += [double]::Parse($s.time_s, $inv) } catch { }
    }
  }
  $wsVals = @()
  foreach ($s in $samples) {
    if ($s.ws_mb -ne '') {
      try { $wsVals += [double]::Parse($s.ws_mb, $inv) } catch { }
    }
  }

  $latMin = $null; $latAvg = $null; $latMax = $null; $latP95 = $null
  if ($lat.Count -gt 0) {
    $latMin = ($lat | Measure-Object -Minimum).Minimum
    $latAvg = ($lat | Measure-Object -Average).Average
    $latMax = ($lat | Measure-Object -Maximum).Maximum
    $latP95 = Get-P95 $lat
  }
  $wsMax = $null
  if ($wsVals.Count -gt 0) { $wsMax = ($wsVals | Measure-Object -Maximum).Maximum }

  $codes = @($samples | Where-Object { $_.http_code -ne '' } | Group-Object http_code | ForEach-Object { $_.Name + '=' + $_.Count })
  $errCount = 0
  if (Test-Path $outLog) { $errCount = @(Select-String -Path $outLog -Pattern 'level=error|level=fatal|panic').Count }

  $result = 'FAIL'
  if (-not $crash -and $n -gt 0 -and $apiOkCount -eq $n -and ($probeOk / $n) -ge 0.95) { $result = 'PASS' }

  $lines = @()
  $lines += 'KIBERKIT MINI SOAK SUMMARY'
  $lines += 'start: ' + $start.ToString('yyyy-MM-dd HH:mm:ss')
  $lines += 'end: ' + $end.ToString('yyyy-MM-dd HH:mm:ss')
  $lines += 'duration_min: ' + (Fmt (($end - $start).TotalMinutes) '0.0')
  $verText = ''
  try { $verText = [string]$version.version } catch { $verText = [string]$version }
  $lines += 'mihomo_version: ' + $verText
  $lines += 'pid: ' + $proc.Id
  $lines += 'config_sha256: ' + (Get-FileHash -Path $cfg -Algorithm SHA256).Hash
  $lines += 'samples: ' + $n
  $lines += 'api_ok: ' + $apiOkCount + '/' + $n
  $lines += 'probe_ok: ' + $probeOk + '/' + $n
  $lines += 'http_codes: ' + ($codes -join ',')
  if ($lat.Count -gt 0) {
    $lines += 'latency_s_min: ' + (Fmt $latMin '0.000')
    $lines += 'latency_s_avg: ' + (Fmt $latAvg '0.000')
    $lines += 'latency_s_p95: ' + (Fmt $latP95 '0.000')
    $lines += 'latency_s_max: ' + (Fmt $latMax '0.000')
  }
  if ($wsVals.Count -gt 0) {
    $lines += 'ws_mb_first: ' + (Fmt $wsVals[0] '0.0')
    $lines += 'ws_mb_last: ' + (Fmt $wsVals[$wsVals.Count - 1] '0.0')
    $lines += 'ws_mb_max: ' + (Fmt $wsMax '0.0')
  }
  if ($speeds.Count -gt 0) {
    $lines += 'speed_mbps_all: ' + (($speeds | ForEach-Object { $_.mbpsS }) -join ', ')
    $sm = ($speeds | Measure-Object -Property mbps -Minimum -Maximum -Average)
    $lines += 'speed_mbps_min: ' + (Fmt $sm.Minimum '0.00')
    $lines += 'speed_mbps_avg: ' + (Fmt $sm.Average '0.00')
    $lines += 'speed_mbps_max: ' + (Fmt $sm.Maximum '0.00')
  }
  $lines += 'crash: ' + $crash
  $lines += 'error_log_lines: ' + $errCount
  $lines += 'SOAK_RESULT: ' + $result

  Set-Content -Path (Join-Path $outDir 'summary.txt') -Value $lines -Encoding ASCII
  foreach ($ln in $lines) { Write-Host $ln }
  Log ('finished: ' + $result)
  if ($result -eq 'PASS') { $exitCode = 0 } else { $exitCode = 1 }
}
finally {
  if ($proc) {
    if (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue) {
      Stop-Process -Id $proc.Id -Force
      Log ('stopped mihomo pid=' + $proc.Id)
    }
  }
  Start-Sleep -Seconds 2
  $left = @()
  foreach ($p in @($ProxyPort, $ApiPort, $DnsPort)) {
    $c = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue
    if ($c) { $left += $p.ToString() }
  }
  if ($left.Count -gt 0) { Log ('WARN ports still busy: ' + ($left -join ', ')) } else { Log 'ports released' }
}

exit $exitCode
