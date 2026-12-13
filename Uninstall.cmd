@echo off
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0ZZZ-DLSS.ps1" -Mode Uninstall
pause
