# deploy_full_profile.ps1 - upload full profile template and switch control API.
# WARP keys are read from the live client1 profile and written only to the VPS
# config; they are never printed or committed.
# ASCII only.

param(
    [string]$Vps = 'root@46.226.165.226',
    [string]$LiveProfile = 'C:\OpenCode\KiberkitMini\configs\client1\profiles\client1.yaml',
    [string]$RequestId = 'req_95ce5da1cb4d9a3e'
)

$ErrorActionPreference = 'Stop'
$repo = 'C:\OpenCode\Kiberkit-Mini'
$template = Join-Path $repo 'server\profile.full.template.yaml'
$control = Join-Path $repo 'server\kk_control.py'
$ctl = Join-Path $repo 'server\kkctl.py'
foreach ($p in @($template, $control, $ctl, $LiveProfile)) {
    if (-not (Test-Path $p)) { throw ('missing: ' + $p) }
}

function Get-BlockValue([string[]]$Lines, [string]$TypeName, [string]$Key) {
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match ('^\s*type:\s*' + [regex]::Escape($TypeName) + '\s*$')) { $start = $i; break }
    }
    if ($start -lt 0) { throw ('proxy type not found: ' + $TypeName) }
    $from = [Math]::Max(0, $start - 12)
    $to = [Math]::Min($Lines.Count - 1, $start + 20)
    for ($i = $from; $i -le $to; $i++) {
        if ($Lines[$i] -match ('^\s*' + [regex]::Escape($Key) + ':\s*(.+?)\s*$')) {
            return $Matches[1].Trim('"')
        }
    }
    throw ('key not found: ' + $TypeName + '/' + $Key)
}

$liveText = [IO.File]::ReadAllText($LiveProfile, [Text.Encoding]::UTF8)
$liveLines = @($liveText -split "`r?`n")
$warpPriv = Get-BlockValue $liveLines 'masque' 'private-key'
$warpPub = Get-BlockValue $liveLines 'masque' 'public-key'

$rawConfig = ssh -o BatchMode=yes -o ConnectTimeout=10 $Vps 'cat /opt/kiberkit-control/config.json' 2>&1 | Out-String
$config = $rawConfig | ConvertFrom-Json
$config | Add-Member -NotePropertyName warp_private_key -NotePropertyValue $warpPriv -Force
$config | Add-Member -NotePropertyName warp_public_key -NotePropertyValue $warpPub -Force
$config.profile_template = '/opt/kiberkit-control/profile.full.template.yaml'
$tmp = Join-Path $env:TEMP ('kk-config-' + [guid]::NewGuid().ToString('N') + '.json')
[IO.File]::WriteAllText($tmp, ($config | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))

try {
    scp -q $template ($Vps + ':/opt/kiberkit-control/profile.full.template.yaml.new')
    scp -q $control ($Vps + ':/opt/kiberkit-control/kk_control.py.new')
    scp -q $ctl ($Vps + ':/opt/kiberkit-control/kkctl.py.new')
    scp -q $tmp ($Vps + ':/opt/kiberkit-control/config.json.new')
    $remote = @'
set -e
cd /opt/kiberkit-control
stamp=$(date +%Y%m%d-%H%M%S)
cp -a config.json config.json.bak-full-$stamp
cp -a kk_control.py kk_control.py.bak-full-$stamp
cp -a kkctl.py kkctl.py.bak-full-$stamp
mv profile.full.template.yaml.new profile.full.template.yaml
mv kk_control.py.new kk_control.py
mv kkctl.py.new kkctl.py
mv config.json.new config.json
chown root:root profile.full.template.yaml kk_control.py kkctl.py config.json
chmod 600 config.json
python3 -m py_compile kk_control.py kkctl.py
systemctl restart kit-control.service
sleep 1
echo service=$(systemctl is-active kit-control.service)
python3 kkctl.py reprofile __REQUEST__
'@
    $remote = $remote.Replace('__REQUEST__', $RequestId)
    ssh -o BatchMode=yes -o ConnectTimeout=10 $Vps $remote 2>&1 | Out-String
} finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}
exit 0
