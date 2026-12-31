@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Manage.ps1" -Action Install
set "rc=%errorlevel%"
pause
exit /b %rc%
