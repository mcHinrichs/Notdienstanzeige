@echo off
rem Beendet die Notdienst-Anzeige (nur das Anzeige-Fenster, normale Chrome-Fenster bleiben offen)
powershell.exe -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*Notdienst.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
powershell.exe -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='chrome.exe' OR Name='msedge.exe'\" | Where-Object { $_.CommandLine -like '*NotdienstAnzeige*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
echo Notdienst-Anzeige beendet.
timeout /t 3 >nul
