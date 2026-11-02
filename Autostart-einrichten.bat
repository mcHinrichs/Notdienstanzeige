@echo off
rem Legt eine Verknuepfung im Autostart-Ordner an, damit die Anzeige beim Anmelden startet
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Startup')+'\Notdienst-Anzeige.lnk'); $s.TargetPath='%~dp0Starten.bat'; $s.WorkingDirectory='%~dp0'; $s.WindowStyle=7; $s.Save()"
echo Autostart eingerichtet. Die Notdienst-Anzeige startet ab jetzt automatisch nach dem Anmelden.
pause
