# Проверка стабильности DNS-резолва через mihomo (DoH через туннель)
# 10 последовательных резолвов gemini.google.com и chatgpt.com через локальный DNS mihomo
$names = @("gemini.google.com", "chatgpt.com")
foreach ($n in $names) {
    $ok = 0; $ips = @()
    for ($i = 1; $i -le 10; $i++) {
        $t = curl.exe -sS -o NUL -w "%{time_total}" --doh-url https://cloudflare-dns.com/dns-query -x http://127.0.0.1:7890 -m 20 "https://$n/" 2>$null
        if ($LASTEXITCODE -eq 0) { $ok++ }
        Start-Sleep -Milliseconds 200
    }
    Write-Output ("DoH-direct {0}: OK={1}/10" -f $n, $ok)
}
# Через системный DNS-порт mihomo (127.0.0.1:1053) — резолв имени должен работать
foreach ($n in $names) {
    $r = nslookup $n 127.0.0.1 2>&1 | Out-String
    $addr = ([regex]::Matches($r, 'Address.*?:\s*(\d+\.\d+\.\d+\.\d+)') | Where-Object { $_.Groups[1].Value -ne '127.0.0.1' } | Select-Object -First 1).Groups[1].Value
    Write-Output ("mihomo-DNS {0} -> {1}" -f $n, $addr)
}
