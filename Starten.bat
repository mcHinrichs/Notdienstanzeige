@echo off
rem Startet die Notdienst-Anzeige (Daten-Aktualisierung + Vollbild-Anzeige in Google Chrome)
start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Notdienst.ps1"
