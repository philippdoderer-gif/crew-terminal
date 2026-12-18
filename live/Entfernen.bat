@echo off
title Crew Terminal Live-Bruecke entfernen
reg delete "HKCU\Software\Classes\crewlive" /f >nul 2>&1
echo Der Startknopf ist abgemeldet. Die Dateien in diesem Ordner kannst du einfach loeschen.
echo.
pause
