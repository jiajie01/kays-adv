@echo off
rem One-click launcher for kays-adv (Godot 4 windowed game). Double-click this file.
rem Optional: set GODOT_BIN to a Godot executable, or pass extra Godot args after the file name.
setlocal

set "PROJECT_DIR=%~dp0"
if "%PROJECT_DIR:~-1%"=="\" set "PROJECT_DIR=%PROJECT_DIR:~0,-1%"

if not exist "%PROJECT_DIR%\project.godot" (
  echo [ERROR] project.godot not found. Put this script in the project root.
  pause
  exit /b 1
)

set "GODOT_EXE="
if defined GODOT_BIN if exist "%GODOT_BIN%" set "GODOT_EXE=%GODOT_BIN%"
if not defined GODOT_EXE if exist "%LOCALAPPDATA%\WorkBuddy-Apps\Godot4.7.2\godot.cmd" set "GODOT_EXE=%LOCALAPPDATA%\WorkBuddy-Apps\Godot4.7.2\godot.cmd"
if not defined GODOT_EXE if exist "%LOCALAPPDATA%\WorkBuddy-Apps\Godot4.7.2\Godot_v4.7.2-stable_win64.exe" set "GODOT_EXE=%LOCALAPPDATA%\WorkBuddy-Apps\Godot4.7.2\Godot_v4.7.2-stable_win64.exe"
if not defined GODOT_EXE if exist "%ProgramFiles%\Godot\godot.exe" set "GODOT_EXE=%ProgramFiles%\Godot\godot.exe"
if not defined GODOT_EXE for %%G in (godot4.exe godot.exe) do if not defined GODOT_EXE (where %%G >nul 2>nul && set "GODOT_EXE=%%G")

if not defined GODOT_EXE (
  echo [ERROR] Godot 4 not found. Add godot4/godot to PATH or set GODOT_BIN.
  pause
  exit /b 1
)

echo [run_game] Godot: %GODOT_EXE%
echo [run_game] Project: %PROJECT_DIR%
if "%~1"=="" (
  start "" "%GODOT_EXE%" --path "%PROJECT_DIR%"
) else (
  "%GODOT_EXE%" --path "%PROJECT_DIR%" %*
)
endlocal
