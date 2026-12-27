@echo off
setlocal DisableDelayedExpansion
if /i not "%~1"=="/auto" goto launch
if not defined LOCALAPPDATA goto failed
set "control=%LOCALAPPDATA%\ShogunShowdownAutoplay"
if not exist "%control%\." mkdir "%control%"
if not exist "%control%\." goto failed
if exist "%control%\stop-cuda.request" goto launch
>>"%control%\start-cuda.request" echo start || goto failed
goto launch

:failed
echo Could not request automatic combat. Press F9 in the game.

:launch
start "" "steam://rungameid/2084000"
