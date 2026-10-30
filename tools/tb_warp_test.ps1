# tb_warp_test.ps1 - run turbobit free-download API via WARP proxy (current route)
# Latin only (PS 5.1 / UTF-8 safety)
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
$J = "$env:TEMP\tbflow2-local.jar"
Remove-Item $J -ErrorAction SilentlyContinue
$ID = 'j7xs16zico8y'

$hits = @(
  @{ p = '/download/info';   b = '{"fileId":"j7xs16zico8y","referrer":"https://turbobit.net/j7xs16zico8y.html","site":"turbobit.net","shortDomain":"turbobit.net"}' },
  @{ p = '/download/free/init';    b = '{"fileId":"j7xs16zico8y"}' },
  @{ p = '/download/free/prepare'; b = '{"fileId":"j7xs16zico8y"}' },
  @{ p = '/download/free/start';   b = '{"fileId":"j7xs16zico8y"}' }
)

$i = 0
foreach ($h in $hits) {
  $i++
  $out = "$env:TEMP\tb2resp$i.txt"
  Remove-Item $out -ErrorAction SilentlyContinue
  Write-Host "--- $($h.p) via WARP:"
  & curl.exe -s -x http://127.0.0.1:7890 -b $J -c $J -A $UA `
    -H 'Content-Type: application/json' -H 'Accept: application/json' `
    -H "Referer: https://turbobit.net/$ID.html" -H 'Origin: https://turbobit.net' `
    -X POST "https://app.turbobit.net/api$($h.p)" -d $h.b --max-time 25 `
    -o $out -w 'HTTP=%{http_code}'
  Write-Host ''
  if (Test-Path $out) {
    $raw = [IO.File]::ReadAllText($out, [Text.UTF8Encoding]::new($false))
    if ($raw.Length -gt 800) { $raw = $raw.Substring(0, 800) }
    Write-Host $raw
  }
}
