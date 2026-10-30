<#
  make_client_kit.ps1 - add a ready client config into the shared kit.

  The kit holds the program ONCE (kiberkit\KiberportalX\). Every client gets
  his own config folder: kiberkit\configs\client<N>\   (profiles + settings).
  Start.bat picks the config automatically: the ONLY folder left in
  "configs" (if exactly one is there).

  Usage:
    .\tools\make_client_kit.ps1 -Slot 5    # create WG slot 5 on VPS + configs\client5

  Template (exact literals replaced): configs\client11 = slot 10.8.2.11.
  Slots are created WITHOUT preshared key by default (the 2.0.1 core drops
  PSK handshake responses; see add_wg_client.sh). If the server output does
  contain a preshared-key, it is inserted after the private-key line.
  WireGuard keeps ONE endpoint per peer - every machine MUST get its own slot.
#>
param(
  [Parameter(Mandatory = $true)][ValidateRange(2, 254)][int]$Slot
)
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$tmpl = Join-Path $root 'kiberkit\configs\client11'
$dst  = Join-Path $root "kiberkit\configs\client$Slot"

$T_ip    = 'ip: 10.8.2.11/24'
$T_priv  = 'private-key: WFCwf/dNBiCyjW+AMVor7az0pWRSwbebsxMs57uB9Vs='

if ($Slot -eq 11) { throw 'slot 11 is the template itself - pick another slot.' }
if ($Slot -eq 2)  { throw 'slot 2 must NOT be used: 10.8.2.2 is the SERVER address (wg0 interface).' }
if ($Slot -eq 1)  { throw 'slot 1 belongs to the owners machine - pick another slot.' }
if (Test-Path $dst) {
  throw ("$dst already exists.`nTo rebuild it: delete the folder, revoke the old peer" +
         " (rm_wg_client.sh) and run this script again.")
}
if (-not (Test-Path (Join-Path $tmpl 'profiles'))) { throw "template not found: $tmpl" }

Write-Host "== 1/3 creating WG slot $Slot on VPS 46.226.165.226 ..."
$out = (ssh -o ConnectTimeout=10 root@46.226.165.226 "sh /opt/add_wg_client.sh $Slot") -join "`n"
$out | Write-Host
if ($out -notmatch 'client pub: (\S+)')  { throw 'VPS did not return a public key - slot not created?' }
$pub = $Matches[1]
if ($out -notmatch 'private-key: (\S+)') { throw 'no private key in VPS output.' }
$priv = $Matches[1]
$presh = $null
if ($out -match 'preshared-key: (\S+)')  { $presh = $Matches[1] }

Write-Host "== 2/3 building configs\client$Slot ..."
Copy-Item $tmpl $dst -Recurse
$prof = Get-ChildItem (Join-Path $dst 'profiles') -Filter *.yaml | Select-Object -First 1
$text = [IO.File]::ReadAllText($prof.FullName, [Text.UTF8Encoding]::new($false))
if (-not $text.Contains($T_ip))   { throw "template ip not found in $($prof.Name) - template changed?" }
if (-not $text.Contains($T_priv)) { throw 'template private-key not found - template changed?' }
$text = $text.Replace($T_ip,   "ip: 10.8.2.$Slot/24")
$text = $text.Replace($T_priv, "private-key: $priv")
if ($presh) {
  # template is psk-free - insert the psk line right after the private-key line
  $pkLine = "private-key: $priv"
  if (-not $text.Contains($pkLine)) { throw 'private-key line not found after replace - template changed?' }
  $text = $text.Replace($pkLine + "`n", $pkLine + "`n    preshared-key: $presh`n")
  if (-not $text.Contains("preshared-key: $presh")) { throw 'preshared-key insert failed.' }
}
[IO.File]::WriteAllText($prof.FullName, $text, [Text.UTF8Encoding]::new($false))

Write-Host ''
Write-Host "== 3/3 DONE"
Write-Host "  config     : $dst"
Write-Host "  slot       : 10.8.2.$Slot"
Write-Host "  public key : $pub"
Write-Host "  private key: $priv"
Write-Host 'Record the slot in CLIENTS.md. To revoke:'
Write-Host "  ssh root@46.226.165.226 `"sh /opt/rm_wg_client.sh '$pub'`""
