# make_remote_pack.ps1 - pack the field set into one archive to send to a client.
#
# The archive contains: project\ (git clone), kit\ (program + ONE profile),
# rules\, the field scripts, CLIENT-GUIDE.md and a short CLIENT-START.txt.
# The client extracts it, follows CLIENT-START.txt, and sends back
# reports\*.zip + patches\*.patch (or the whole field folder).
#
# Usage:
#   powershell -File tools\field\make_remote_pack.ps1 -Client 22 -Out C:\Temp\handout
# ASCII only (PowerShell 5.1).

param(
    [Parameter(Mandatory = $true)][int]$Client,
    [string]$Out = '',
    [string]$Stage = '',
    [string]$Root = ''
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent }
if (-not $Out) { $Out = Join-Path $Root 'kiberkit-client-distr\remote' }
if (-not $Stage) { $Stage = Join-Path $env:TEMP ("field-pack-client$Client") }

New-Item -ItemType Directory -Path $Out -Force | Out-Null

Write-Host 'building the field set...'
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'make_field_kit.ps1') `
    -Client $Client -Out $Stage -Root $Root | Out-Null

$name = "client$Client"
@"
КАК ЗАПУСТИТЬ ПРОВЕРКУ (для клиента)

1. Распакуйте этот архив на диск C: (правая кнопка -> Извлечь все), получится папка
   C:\kiber-field
2. Нажмите Win+X -> "Windows PowerShell (адКиберкитстратор)" -> Да
3. Введите по очереди (после каждой строки - Enter):

   cd C:\kiber-field
   powershell -ExecutionPolicy Bypass -File .\preflight.ps1
   powershell -ExecutionPolicy Bypass -File .\field.ps1

4. Дождитесь слова READY (1-2 минуты). Если появилось admin: False - окно
   открыто без прав адКиберкитстратора, начните с шага 2 заново.
5. Проверьте сайты: выполните три команды из раздела 2.3 файла CLIENT-GUIDE.md.
6. Соберите отчёт:

   powershell -ExecutionPolicy Bypass -File .\collect.ps1

7. Отправьте обратно: файл из папки reports (zip) и, если есть, patches\*.patch.
   Ничего не удаляйте и не меняйте в папке kit\configs.
"@ | Set-Content -Path (Join-Path $Stage 'CLIENT-START.txt') -Encoding utf8

$stamp = Get-Date -Format 'yyyyMMdd'
$zip = Join-Path $Out ("kiber-field-$name-$stamp.zip")
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $Stage '*') -DestinationPath $zip -Force

$sums = Join-Path $Out 'CHECKSUMS.txt'
$line = ('{0}  {1}' -f (Get-FileHash $zip -Algorithm SHA256).Hash, (Split-Path $zip -Leaf))
Add-Content -Path $sums -Value $line -Encoding utf8

$mb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host ("remote pack: {0} ({1} MB)" -f $zip, $mb)
Write-Host ("sha256: {0}" -f $line)
Remove-Item $Stage -Recurse -Force
