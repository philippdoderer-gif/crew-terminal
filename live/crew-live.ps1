# Crew Terminal - Live-Bruecke fuer FS2EFB (Xbox -> PC -> Crew Terminal im Browser)
# Nimmt die Flugdaten der FS2EFB-Toolbar auf Port 5544 an und stellt sie
# unter http://localhost:5544/live fuer die App bereit. Keine Admin-Rechte.
# Optional: KI-Lotse. Ist mit KI-Schluessel-einrichten.bat ein eigener Claude-API-Schluessel
# hinterlegt, leitet /ai Funksprueche an die Claude API weiter. Der Schluessel bleibt auf diesem PC.
$Port = 5544
$ErrorActionPreference = 'Continue'
$latest = $null; $lastAt = [DateTime]::MinValue; $count = 0
$ring = New-Object System.Collections.Generic.List[object]
$traffic = @{}; $tcount = 0
$config = '{"webPort":5544,"tcpPort":49002,"transportMode":"UDP_SERVER","dataFrequency":4,"trafficRange":60,"trafficFrequency":4,"nmea":{"GPGGA":false,"GPRMC":false,"LXWP0":false,"XGPS":false,"XATT":false,"XTRAFFIC_GND":false,"XTRAFFIC_AIR":false,"GDL90_GND":false,"GDL90_AIR":false,"PFLAA_GND":false,"PFLAA_AIR":false}}'

# --- KI-Lotse ---
$KeyFile = Join-Path $(if ($env:APPDATA) { $env:APPDATA } else { $HOME }) 'CrewTerminal\ki-schluessel.txt'
$AiUrl = if ($env:CT_AI_URL) { $env:CT_AI_URL } else { 'https://api.anthropic.com/v1/messages' }
function Get-AiKey {
  if ($env:ANTHROPIC_API_KEY) { return $env:ANTHROPIC_API_KEY }
  if (-not (Test-Path $KeyFile)) { return $null }
  try { $ss = (Get-Content $KeyFile -Raw).Trim() | ConvertTo-SecureString; return [Net.NetworkCredential]::new('', $ss).Password } catch { return $null }
}
$AiKey = Get-AiKey
$AiOrigins = @('https://philippdoderer-gif.github.io', 'null')
$AiCalls = 0
$pool = [RunspaceFactory]::CreateRunspacePool(1, 4); $pool.Open()
$AiWorker = {
  param($client, $stream, $key, $json, $url)
  function Send2($code, $status, $body) {
    $b = [Text.Encoding]::UTF8.GetBytes($body)
    $h = "HTTP/1.1 $code $status`r`nContent-Type: application/json; charset=utf-8`r`nContent-Length: $($b.Length)`r`n" +
         "Access-Control-Allow-Origin: *`r`nAccess-Control-Allow-Private-Network: true`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($h); $stream.Write($hb, 0, $hb.Length); $stream.Write($b, 0, $b.Length); $stream.Flush()
  }
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $req = [Net.HttpWebRequest]::Create($url)
    $req.Method = 'POST'; $req.ContentType = 'application/json'; $req.Timeout = 20000
    $req.Headers.Add('x-api-key', $key); $req.Headers.Add('anthropic-version', '2023-06-01')
    $out = [Text.Encoding]::UTF8.GetBytes($json); $req.ContentLength = $out.Length
    $rs = $req.GetRequestStream(); $rs.Write($out, 0, $out.Length); $rs.Close()
    try { $resp = $req.GetResponse() } catch [Net.WebException] { $resp = $_.Exception.Response; if (-not $resp) { throw } }
    $code = [int]$resp.StatusCode
    $sr = [IO.StreamReader]::new($resp.GetResponseStream(), [Text.Encoding]::UTF8); $body = $sr.ReadToEnd(); $sr.Close()
    Send2 200 'OK' ('{"ok":' + ($(if ($code -lt 300) { 'true' } else { 'false' })) + ',"status":' + $code + ',"r":' + $body + '}')
  } catch {
    $m = ($_.Exception.Message -replace '[\\"]', ' ' -replace '[\r\n]', ' ')
    try { Send2 200 'OK' ('{"ok":false,"status":0,"err":"' + $m + '"}') } catch { }
  } finally { $client.Close() }
}

function Send($stream, [int]$code, [string]$status, [string]$type, [string]$body) {
  $b = [Text.Encoding]::UTF8.GetBytes($body)
  $h = "HTTP/1.1 $code $status`r`nContent-Type: $type`r`nContent-Length: $($b.Length)`r`n" +
       "Access-Control-Allow-Origin: *`r`nAccess-Control-Allow-Methods: GET, POST, OPTIONS`r`n" +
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
if ($AiKey) { Write-Host "  KI-Lotse bereit (eigener Claude-API-Schluessel gefunden)." -ForegroundColor Green }
else { Write-Host "  KI-Lotse aus: kein Schluessel. Einrichten mit KI-Schluessel-einrichten.bat" -ForegroundColor DarkGray }
Write-Host "  Fenster offen lassen, solange du fliegst. Schliessen beendet die Bruecke." -ForegroundColor Gray
Write-Host ""

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $Port)
try { $listener.Start() } catch { Write-Host "Port $Port ist belegt. Laeuft die Bruecke schon in einem anderen Fenster?" -ForegroundColor Red; Read-Host "Enter zum Beenden"; exit 1 }

while ($true) {
  $client = $listener.AcceptTcpClient(); $handed = $false
  try {
    $client.ReceiveTimeout = 2000; $client.SendTimeout = 2000
    $stream = $client.GetStream()
    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 4096, $true)
    $line = $reader.ReadLine()
    $origin = $null; $clen = 0
    while ($true) { $h = $reader.ReadLine(); if ($h -eq $null -or $h -eq '') { break }
      if ($h -match '^(?i)origin:\s*(.*)$') { $origin = $Matches[1].Trim() }
      elseif ($h -match '^(?i)content-length:\s*(\d+)') { $clen = [int]$Matches[1] } }
    if (-not $line) { continue }
    $parts = $line.Split(' '); $method = $parts[0]; $target = if ($parts.Length -gt 1) { $parts[1] } else { '/' }
    $path = $target; $query = ''
    $qi = $target.IndexOf('?'); if ($qi -ge 0) { $path = $target.Substring(0, $qi); $query = $target.Substring($qi + 1) }
    if ($method -eq 'OPTIONS') { Send $stream 204 'No Content' 'text/plain' ''; continue }
    if ($path -eq '/ai/status') {
      if (-not $AiKey) { $AiKey = Get-AiKey }
      Send $stream 200 'OK' 'application/json' ('{"ok":true,"key":' + $(if ($AiKey) { 'true' } else { 'false' }) + ',"calls":' + $AiCalls + '}'); continue
    }
    if ($path -eq '/ai' -and $method -eq 'POST') {
      $local = [Net.IPAddress]::IsLoopback($client.Client.RemoteEndPoint.Address)
      if (-not $local -or ($origin -and $AiOrigins -notcontains $origin -and $origin -notmatch '^https?://(localhost|127\.0\.0\.1)(:\d+)?$')) {
        Send $stream 403 'Forbidden' 'application/json' '{"ok":false,"err":"nicht erlaubt"}'; continue }
      if (-not $AiKey) { $AiKey = Get-AiKey }
      if (-not $AiKey) { Send $stream 200 'OK' 'application/json' '{"ok":false,"err":"kein Schluessel"}'; continue }
      if ($clen -le 0 -or $clen -gt 60000) { Send $stream 413 'Too Large' 'application/json' '{"ok":false,"err":"Anfrage zu gross"}'; continue }
      $buf = New-Object char[] $clen; $got = 0
      while ($got -lt $clen) { $n = $reader.Read($buf, $got, $clen - $got); if ($n -le 0) { break }; $got += $n }
      try { $in = (-join $buf[0..($got - 1)]) | ConvertFrom-Json } catch { Send $stream 400 'Bad Request' 'application/json' '{"ok":false,"err":"kein JSON"}'; continue }
      # Modell und Grenzen legt die Bruecke fest, nicht die Webseite.
      $req = [ordered]@{ model = 'claude-haiku-5-5'; max_tokens = 500; system = [string]$in.system; messages = @($in.messages | Select-Object -Last 16)
        output_config = [ordered]@{ effort = 'low' } }
      if ($in.schema) { $req.output_config.format = [ordered]@{ type = 'json_schema'; schema = $in.schema } }
      $json = $req | ConvertTo-Json -Depth 30 -Compress
      $client.ReceiveTimeout = 30000; $client.SendTimeout = 30000
      $ps = [PowerShell]::Create(); $ps.RunspacePool = $pool
      [void]$ps.AddScript($AiWorker).AddArgument($client).AddArgument($stream).AddArgument($AiKey).AddArgument($json).AddArgument($AiUrl)
      [void]$ps.BeginInvoke(); $handed = $true; $AiCalls++
      if ($AiCalls -eq 1) { Write-Host "  KI-Lotse antwortet (erste Anfrage an Claude)." -ForegroundColor Green }
      continue
    }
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
  } catch { } finally { if (-not $handed) { $client.Close() } }
}
