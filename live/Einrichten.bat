@echo off
title Crew Terminal Live-Bruecke einrichten
rem Meldet den Link crewlive:// fuer diesen Benutzer an. Danach startet der Knopf
rem "Live-Bruecke starten" in der App die Bruecke direkt. Keine Admin-Rechte noetig.
reg add "HKCU\Software\Classes\crewlive" /ve /d "URL:Crew Terminal Live-Bruecke" /f >nul
reg add "HKCU\Software\Classes\crewlive" /v "URL Protocol" /d "" /f >nul
reg add "HKCU\Software\Classes\crewlive\shell\open\command" /ve /d "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"%~dp0crew-live.ps1\"" /f >nul
if errorlevel 1 (
  echo Einrichten hat nicht geklappt.
) else (
  echo Fertig. Der Knopf "Live-Bruecke starten" in der App startet jetzt die Bruecke.
  echo Wenn du diesen Ordner verschiebst, fuehre Einrichten.bat danach noch einmal aus.
)
echo.
pause
