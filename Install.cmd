@echo off
setlocal
set "SHELL64=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "SHELL64=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if "%~1"=="" (
  "%SHELL64%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1" -Mode Install
) else (
  "%SHELL64%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1" -Mode Install -GameDir "%~1"
)
set "result=%errorlevel%"
if not defined SIDESTEP_NO_PAUSE pause
exit /b %result%
