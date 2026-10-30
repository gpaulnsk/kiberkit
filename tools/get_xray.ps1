# Download xray-core for Windows through working proxy and unzip
$proxy = "http://127.0.0.1:7890"
$ver = (curl.exe -sS -x $proxy -m 30 https://api.github.com/repos/XTLS/Xray-core/releases/latest | ConvertFrom-Json).tag_name
Write-Output "latest version: $ver"
$url = "https://github.com/XTLS/Xray-core/releases/download/$ver/Xray-windows-64.zip"
$zip = "$env:TEMP\xray-win.zip"
$dest = "C:\Temp\!Test opencode\xray-test"
curl.exe -sSL -x $proxy -m 120 -o $zip $url
if ($LASTEXITCODE -ne 0) { Write-Output "DOWNLOAD FAILED"; exit 1 }
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Expand-Archive -Path $zip -DestinationPath $dest -Force
Get-ChildItem $dest | Select-Object Name, Length | Format-Table -AutoSize
