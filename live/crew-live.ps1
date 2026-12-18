# Crew Terminal - Live-Bruecke fuer FS2EFB (Xbox -> PC -> Crew Terminal im Browser)
# Nimmt die Flugdaten der FS2EFB-Toolbar auf Port 5544 an und stellt sie
# unter http://localhost:5544/live fuer die App bereit. Kein Internet, keine Admin-Rechte.
$Port = 5544
$ErrorActionPreference = 'Continue'
$latest = $null; $lastAt = [DateTime]::MinValue; $count = 0
$ring = New-Object System.Collections.Generic.List[object]
$traffic = @{}; $tcount = 0
$config = '{"webPort":5544,"tcpPort":49002,"transportMode":"UDP_SERVER","dataFrequency":4,"trafficRange":60,"trafficFrequency":4,"nmea":{"GPGGA":false,"GPRMC":false,"LXWP0":false,"XGPS":false,"XATT":false,"XTRAFFIC_GND":false,"XTRAFFIC_AIR":false,"GDL90_GND":false,"GDL90_AIR":false,"PFLAA_GND":false,"PFLAA_AIR":false}}'

function Send($stream, [int]$code, [string]$status, [string]$type, [string]$body) {
  $b = [Text.Encoding]::UTF8.GetBytes($body)
  $h = "HTTP/1.1 $code $status`r`nContent-Type: $type`r`nContent-Length: $($b.Length)`r`n" +
       "Access-Control-Allow-Origin: *`r`nAccess-Control-Allow-Methods: GET, OPTIONS`r`n" +
       "Access-Control-Allow-Headers: *`r`nAccess-Control-Allow-Private-Network: true`r`n" +
       "Cache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [Text.Encoding]::ASCII.GetBytes($h)
  $stream.Write($hb, 0, $hb.Length); if ($b.Length) { $stream.Write($b, 0, $b.Length) }; $stream.Flush()
}

$ips = @()
if (Get-Command Get-NetIPAddress -ErrorAction SilentlyContinue) {
  $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.InterfaceAlias -notmatch 'vEthernet|VirtualBox|VMware|Loopback|WSL' } | ForEach-Object { $_.IPAddress })
}
if (-not $ips) { $ips = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' -and $_.IPAddressToString -notlike '127.*' } | ForEach-Object { $_.IPAddressToString }) }
Write-Host ""
Write-Host "  Crew Terminal Live-Bruecke laeuft." -ForegroundColor Green
Write-Host "  Im FS2EFB-Panel in MSFS als Ziel eintragen:" -ForegroundColor White
foreach ($ip in $ips) { Write-Host ("     {0}:{1}" -f $ip, $Port) -ForegroundColor Yellow }
Write-Host "  Fenster offen lassen, solange du fliegst. Schliessen beendet die Bruecke." -ForegroundColor Gray
Write-Host ""

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $Port)
try { $listener.Start() } catch { Write-Host "Port $Port ist belegt. Laeuft die Bruecke schon in einem anderen Fenster?" -ForegroundColor Red; Read-Host "Enter zum Beenden"; exit 1 }

while ($true) {
  $client = $listener.AcceptTcpClient()
  try {
    $client.ReceiveTimeout = 2000; $client.SendTimeout = 2000
    $stream = $client.GetStream()
    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 4096, $true)
    $line = $reader.ReadLine()
    while ($true) { $h = $reader.ReadLine(); if ($h -eq $null -or $h -eq '') { break } }
    if (-not $line) { continue }
    $parts = $line.Split(' '); $method = $parts[0]; $target = if ($parts.Length -gt 1) { $parts[1] } else { '/' }
    $path = $target; $query = ''
    $qi = $target.IndexOf('?'); if ($qi -ge 0) { $path = $target.Substring(0, $qi); $query = $target.Substring($qi + 1) }
    if ($method -eq 'OPTIONS') { Send $stream 204 'No Content' 'text/plain' ''; continue }
    if ($path -eq '/live') {
      $since = 0
      if ($query -match '(^|&)since=(\d+)') { $since = [long]$Matches[2] }
      $age = if ($latest) { [int]([DateTime]::UtcNow - $lastAt).TotalMilliseconds } else { -1 }
      $sel = @($ring | Where-Object { $_.t -gt $since } | Select-Object -Last 400 | ForEach-Object { $_.j })
      $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      foreach ($k in @($traffic.Keys)) { if ($nowMs - $traffic[$k].t -gt 30000) { $traffic.Remove($k) } }
      $tr = @($traffic.Values | ForEach-Object { $_.j })
      $body = '{"ok":true,"n":' + $count + ',"age":' + $age + ',"s":[' + ($sel -join ',') + '],"tr":[' + ($tr -join ',') + ']}'
      Send $stream 200 'OK' 'application/json' $body; continue
    }
    if ($query) {
      $kv = [ordered]@{}
      foreach ($p in $query.Split('&')) { if (-not $p) { continue }; $e = $p.IndexOf('='); if ($e -lt 0) { continue }
        $k = [Uri]::UnescapeDataString($p.Substring(0, $e)); $v = [Uri]::UnescapeDataString($p.Substring($e + 1).Replace('+', ' ')); $kv[$k] = $v }
      if ($kv.Contains('user')) {
        $kv['t'] = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        $latest = ($kv | ConvertTo-Json -Compress); $lastAt = [DateTime]::UtcNow; $count++
        $ring.Add([pscustomobject]@{ t = $kv['t']; j = $latest }); if ($ring.Count -gt 2400) { $ring.RemoveRange(0, $ring.Count - 2400) }
        if ($count -eq 1) { Write-Host "  Erste Daten vom Simulator empfangen. Verbindung steht." -ForegroundColor Green }
        if ($count % 300 -eq 0) { Write-Host ("  {0} Datenpakete empfangen" -f $count) -ForegroundColor DarkGray }
      }
      elseif ($kv.Contains('traffic') -and $kv.Contains('id')) {
        $kv['t'] = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        $traffic[[string]$kv['id']] = [pscustomobject]@{ t = $kv['t']; j = ($kv | ConvertTo-Json -Compress) }
        $tcount++; if ($tcount -eq 1) { Write-Host "  Verkehr aus dem Simulator kommt an." -ForegroundColor Green }
      }
      Send $stream 200 'OK' 'application/json' $config; continue
    }
    Send $stream 200 'OK' 'text/plain' 'Crew Terminal Live-Bruecke laeuft.'
  } catch { } finally { $client.Close() }
}
