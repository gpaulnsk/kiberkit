# Load test: download 20 MB through proxy
$url = "https://speed.cloudflare.com/__down?bytes=20000000"
$out = "$env:TEMP\cf_test.bin"
$t = curl.exe -sS -o $out -w "%{time_total} %{speed_download}" -x http://127.0.0.1:7890 -m 120 $url 2>&1
$size = (Get-Item $out -ErrorAction SilentlyContinue).Length
Remove-Item $out -Force -ErrorAction SilentlyContinue
Write-Output "20MB download: exit=$LASTEXITCODE time+speed=[$t] size=$size bytes"
if ($LASTEXITCODE -eq 0 -and $size -ge 19000000) { Write-Output "RESULT: OK - full file, no drops" } else { Write-Output "RESULT: FAIL" }
