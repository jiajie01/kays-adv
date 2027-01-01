@echo off
rem One-click launcher for kays-adv (Godot 4 windowed game). Double-click this file.
rem Machine-independent: finds any Godot 4.x via GODOT_BIN env, PATH, or common install locations.
rem Optional: set GODOT_BIN to a Godot executable/directory, or pass extra Godot args after the file name.
setlocal EnableExtensions

set "PROJECT_DIR=%~dp0"
if "%PROJECT_DIR:~-1%"=="\" set "PROJECT_DIR=%PROJECT_DIR:~0,-1%"

if not exist "%PROJECT_DIR%\project.godot" (
  echo [ERROR] project.godot not found. Put this script in the project root.
  pause
  exit /b 1
)

call :find_godot || (
  echo [ERROR] Godot 4 not found. Install Godot 4.x, add it to PATH, or set GODOT_BIN.
  pause
  exit /b 1
)

echo [run_game] Godot: %GODOT_EXE%
echo [run_game] Project: %PROJECT_DIR%
if "%~1"=="" (
  start "" "%GODOT_EXE%" --path "%PROJECT_DIR%"
) else (
  "%GODOT_EXE%" --path "%PROJECT_DIR" %*
)
endlocal
exit /b 0

:find_godot
set "GODOT_EXE="
set "GODOT_VER="

rem 1) GODOT_BIN: executable file, install directory, or command name
if defined GODOT_BIN (
  if exist "%GODOT_BIN%\*" (
    call :probe_dir "%GODOT_BIN%"
    if defined GODOT_EXE goto :godot_ok
  ) else if exist "%GODOT_BIN%" (
    call :probe_exe "%GODOT_BIN%"
    if defined GODOT_EXE goto :godot_ok
  ) else (
    for /f "delims=" %%P in ('where "%GODOT_BIN%" 2^>nul') do (
      call :probe_exe "%%P"
      if defined GODOT_EXE goto :godot_ok
    )
  )
  echo [ERROR] GODOT_BIN=%GODOT_BIN% is not a working Godot 4.x executable/directory.
  exit /b 1
)

rem 2) PATH
for %%G in (godot4.exe godot.exe Godot.exe) do if not defined GODOT_EXE (
  for /f "delims=" %%P in ('where %%G 2^>nul') do (
    call :probe_exe "%%P"
    if defined GODOT_EXE goto :godot_ok
  )
)

rem 3) Common install locations (any Godot 4.x version)
call :scan_root "%LOCALAPPDATA%\WorkBuddy-Apps"
if defined GODOT_EXE goto :godot_ok
call :scan_root "%LOCALAPPDATA%\Programs"
if defined GODOT_EXE goto :godot_ok
call :scan_root "%ProgramFiles%"
if defined GODOT_EXE goto :godot_ok
call :scan_root "%ProgramData%\chocolatey\lib"
if defined GODOT_EXE goto :godot_ok
call :scan_root "%USERPROFILE%\scoop\apps"
if defined GODOT_EXE goto :godot_ok
exit /b 1

:godot_ok
for /f "delims=" %%V in ('"%GODOT_EXE%" --version 2^>nul') do set "GODOT_VER=%%V"
if not defined GODOT_VER set "GODOT_VER=unknown"
echo [run_game] Detected Godot version: %GODOT_VER%
if not "%GODOT_VER:~0,1%"=="4" (
  echo [WARN] Expected Godot 4.x, got "%GODOT_VER%". The game may not run correctly.
)
exit /b 0

:scan_root
if not exist "%~1" exit /b 0
for /d /r "%~1" %%D in (*godot* *Godot*) do (
  if not defined GODOT_EXE call :probe_dir "%%D"
)
exit /b 0

:probe_dir
call :probe_exe "%~1\godot.cmd"
if defined GODOT_EXE exit /b 0
for %%F in ("%~1\Godot_*.exe" "%~1\godot*.exe" "%~1\godot.exe" "%~1\godot4.exe" "%~1\Godot.exe") do (
  if not defined GODOT_EXE call :probe_exe "%%~fF"
)
exit /b 0

:probe_exe
if defined GODOT_EXE exit /b 0
if not exist "%~1" exit /b 0
rem Only accept binaries that answer --version with 4.x
set "PROBE_VER="
for /f "delims=" %%V in ('"%~1" --version 2^>nul') do set "PROBE_VER=%%V"
if defined PROBE_VER if "%PROBE_VER:~0,1%"=="4" set "GODOT_EXE=%~1"
exit /b 0
