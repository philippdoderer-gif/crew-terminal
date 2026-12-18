# Crew Terminal - eigenen Claude-API-Schluessel fuer den KI-Lotsen hinterlegen.
# Der Schluessel wird mit Windows (DPAPI) fuer dein Benutzerkonto verschluesselt in
# %APPDATA%\CrewTerminal\ki-schluessel.txt gespeichert und verlaesst diesen PC nur
# in Richtung api.anthropic.com.
$dir = Join-Path $env:APPDATA 'CrewTerminal'; $file = Join-Path $dir 'ki-schluessel.txt'
Write-Host ""
Write-Host "  KI-Lotse fuer Crew Terminal einrichten" -ForegroundColor Green
Write-Host "  Schluessel anlegen: https://console.anthropic.com  ->  API Keys  ->  Create Key" -ForegroundColor Gray
Write-Host "  (Guthaben unter Billing aufladen, mindestens etwa 5 US-Dollar.)" -ForegroundColor Gray
if (Test-Path $file) { Write-Host "  Es ist schon ein Schluessel hinterlegt. Ein neuer ersetzt ihn. Leer lassen + Enter = loeschen." -ForegroundColor Yellow }
Write-Host ""
$ss = Read-Host "  Schluessel einfuegen (Rechtsklick) und Enter" -AsSecureString
$plain = [Net.NetworkCredential]::new('', $ss).Password.Trim()
if (-not $plain) {
  if (Test-Path $file) { Remove-Item $file; Write-Host "  Schluessel geloescht. Der KI-Lotse ist aus." -ForegroundColor Yellow }
  else { Write-Host "  Nichts eingegeben." -ForegroundColor Yellow }
  return
}
if ($plain -notlike 'sk-ant-*') { Write-Host "  Das sieht nicht wie ein Claude-API-Schluessel aus (beginnt mit sk-ant-). Trotzdem gespeichert." -ForegroundColor Yellow }
Write-Host "  Pruefe den Schluessel bei Anthropic ..." -ForegroundColor Gray
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $null = Invoke-RestMethod -Uri 'https://api.anthropic.com/v1/models?limit=1' -Headers @{ 'x-api-key' = $plain; 'anthropic-version' = '2023-06-01' } -UseBasicParsing
  Write-Host "  Schluessel funktioniert." -ForegroundColor Green
} catch { Write-Host ("  Pruefung fehlgeschlagen: {0}" -f $_.Exception.Message) -ForegroundColor Red; Write-Host "  Gespeichert wird er trotzdem. Guthaben und Schluessel in der Console pruefen." -ForegroundColor Yellow }
New-Item -ItemType Directory -Force -Path $dir | Out-Null
($plain | ConvertTo-SecureString -AsPlainText -Force | ConvertFrom-SecureString) | Set-Content -Path $file -Encoding ASCII
$plain = $null
Write-Host "  Gespeichert. Starte die Live-Bruecke neu, dann ist der KI-Lotse an." -ForegroundColor Green
