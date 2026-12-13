@echo off
if exist "%LOCALAPPDATA%\ZZZ-DLSS-Reset\monitor.log" (
  notepad "%LOCALAPPDATA%\ZZZ-DLSS-Reset\monitor.log"
) else (
  echo No monitor log found.
  pause
)
