# Stability test through Xray SOCKS (client1)
$urls = @("https://gemini.google.com/", "https://chatgpt.com/")
foreach ($u in $urls) {
    $ok = 0; $fail = 0; $times = @()
    for ($i = 1; $i -le 10; $i++) {
        $t = curl.exe -sS -o NUL -w "%{time_total}" -x socks5h://127.0.0.1:10808 -m 30 $u 2>$null
        if ($LASTEXITCODE -eq 0) { $ok++; $times += [double]$t } else { $fail++ }
        Start-Sleep -Milliseconds 300
    }
    $avg = if ($times.Count) { [math]::Round(($times | Measure-Object -Average).Average, 2) } else { -1 }
    $max = if ($times.Count) { [math]::Round(($times | Measure-Object -Maximum).Maximum, 2) } else { -1 }
    Write-Output ("{0}: OK={1}/10 FAIL={2} avg={3}s max={4}s" -f $u, $ok, $fail, $avg, $max)
}
# Load test: 20 MB
$out = "$env:TEMP\cf_xray.bin"
$t = curl.exe -sS -o $out -w "%{time_total} %{speed_download}" -x socks5h://127.0.0.1:10808 -m 120 "https://speed.cloudflare.com/__down?bytes=20000000" 2>&1
$size = (Get-Item $out -ErrorAction SilentlyContinue).Length
Remove-Item $out -Force -ErrorAction SilentlyContinue
Write-Output "20MB via Xray: exit=$LASTEXITCODE time+speed=[$t] size=$size"
