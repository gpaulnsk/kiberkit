param([string]$Server = "127.0.0.1", [int]$Port = 1053, [string]$Name = "gemini.google.com", [int]$QType = 1)

function Build-Query([string]$n, [int]$t) {
    $id = Get-Random -Minimum 1 -Maximum 65535
    $hdr = [byte[]](0x12,0x34, 0x01,0x00, 0x00,0x01, 0x00,0x00, 0x00,0x00, 0x00,0x00)
    $hdr[0] = [byte](($id -shr 8) -band 0xFF); $hdr[1] = [byte]($id -band 0xFF)
    $q = New-Object System.Collections.Generic.List[byte]
    foreach ($lab in $n.Split('.')) { $q.Add([byte]$lab.Length); foreach ($c in [char[]]$lab) { $q.Add([byte][char]$c) } }
    $q.Add(0)
    $q.Add([byte](($t -shr 8) -band 0xFF)); $q.Add([byte]($t -band 0xFF))
    $q.Add(0x00); $q.Add(0x01)
    return $hdr + $q.ToArray()
}

function Parse-Answers([byte[]]$r) {
    if ($r.Length -lt 12) { return "EMPTY/SHORT RESPONSE" }
    $ancount = ($r[6] -shl 8) + $r[7]
    $rcode = $r[3] -band 0x0F
    # skip question: header12 + qname + 4
    $i = 12
    while ($i -lt $r.Length -and $r[$i] -ne 0) { $i += 1 + $r[$i] }
    $i += 5  # null + qtype(2) + qclass(2)
    $out = @("rcode=$rcode ancount=$ancount")
    for ($a = 0; $a -lt $ancount -and $i + 10 -le $r.Length; $a++) {
        if (($r[$i] -band 0xC0) -eq 0xC0) { $i += 2 } else { while ($r[$i] -ne 0) { $i += 1 + $r[$i] }; $i += 1 }
        $type = ($r[$i] -shl 8) + $r[$i+1]
        $rdlen = ($r[$i+8] -shl 8) + $r[$i+9]
        $rdstart = $i + 10
        if ($type -eq 1 -and $rdlen -eq 4) { $out += "A  $([System.Net.IPAddress]::new($r[$rdstart..($rdstart+3)]))" }
        elseif ($type -eq 28 -and $rdlen -eq 16) { $out += "AAAA $([System.Net.IPAddress]::new($r[$rdstart..($rdstart+15)]))" }
        elseif ($type -eq 5) { $out += "CNAME (len $rdlen)" }
        else { $out += "type=$type rdlen=$rdlen" }
        $i = $rdstart + $rdlen
    }
    return $out
}

$q = Build-Query $Name $QType
$udp = New-Object System.Net.Sockets.UdpClient
$udp.Client.ReceiveTimeout = 5000
try {
    $udp.Connect($Server, $Port)
    [void]$udp.Send($q, $q.Length)
    $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
    $resp = $udp.Receive([ref]$ep)
    Write-Host "--- $Name type=$QType from ${Server}:${Port} ---"
    Parse-Answers $resp | ForEach-Object { Write-Host $_ }
} catch { Write-Host "--- $Name type=$QType from ${Server}:${Port} --- FAILED: $($_.Exception.Message)" }
finally { $udp.Close() }
