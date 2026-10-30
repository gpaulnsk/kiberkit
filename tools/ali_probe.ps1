# ali_probe.ps1 — диагностика AliExpress по маршрутам (16.10)
# Маршруты: A = напрямую с РФ-IP (bypass), B = через ядро (mixed-port 7890, фактические правила).
$ErrorActionPreference = 'Continue'
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
$out = 'C:\Temp\!Test opencode\tools\ali_probe_out.txt'
if (Test-Path $out) { Remove-Item $out }
$tmp = Join-Path $env:TEMP 'ali_body.tmp'
$targets = @(
  'https://api.ipify.org',
  'https://www.aliexpress.com/',
  'https://aliexpress.com/',
  'https://ru.aliexpress.com/',
  'https://ae01.alicdn.com/kf/test404.png'
)
$routes = @(
  @{ name = 'A-direct   '; args = @('--noproxy','*') },
  @{ name = 'B-proxy7890'; args = @('--proxy','http://127.0.0.1:7890') }
)
function W($s) { Add-Content -Path $out -Value $s -Encoding UTF8 }
W ('ali_probe ' + (Get-Date -Format 'dd.MM.yyyy HH:mm:ss'))
foreach ($r in $routes) {
  foreach ($t in $targets) {
    if (Test-Path $tmp) { Remove-Item $tmp }
    $fmt = '%{http_code}|%{url_effective}|%{time_total}|%{size_download}|%{num_redirects}'
    $res = & curl.exe -sS -L --max-redirs 8 -m 20 -A $UA -H 'Accept-Language: ru-RU,ru;q=0.9' -o $tmp -w $fmt @($r.args) $t 2>&1
    W ($r.name + ' ' + $t + ' => ' + ($res -join ' '))
    if ($t -notlike '*ipify*' -and (Test-Path $tmp)) {
      $body = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($tmp))
      $title = [regex]::Match($body, '<title[^>]*>(.*?)</title>', 'IgnoreCase,Singleline').Groups[1].Value.Trim()
      if ($title.Length -gt 90) { $title = $title.Substring(0, 90) }
      W ('    title: ' + $title)
      foreach ($mk in @('captcha','recaptcha','geetest','punish','access denied','verify','human','download the app','robot')) {
        $cnt = ([regex]::Matches($body, [regex]::Escape($mk), 'IgnoreCase')).Count
        if ($cnt -gt 0) { W ("    marker '" + $mk + "': " + $cnt) }
      }
    }
  }
}
W 'done'
