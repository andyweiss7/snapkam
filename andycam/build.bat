@echo off
rem ANDY Cam: builds the app on this PC and installs it. Double-click it.
rem   The first run downloads about 1 GB (MSYS2 with the compiler and Qt, ONNX Runtime with
rem   DirectML, the face models) and takes 10 to 20 minutes. Later runs only rebuild.
rem   build.bat --ci   builds and installs without pausing, launching or making shortcuts.
setlocal EnableExtensions
title ANDY Cam - build
cd /d "%~dp0"
set "HERE=%~dp0"
set "INSTALL=%LOCALAPPDATA%\Programs\ANDY Cam"
set "CI_MODE="
if /i "%~1"=="--ci" set "CI_MODE=1"
set "CLSID={6B2A47B0-5C1E-4F43-9C38-2D7E1A9B5E10}"

echo.
echo  ========================================
echo    ANDY Cam - build and install
echo  ========================================
echo.

if exist "%ProgramFiles%\ANDY Cam\ANDY Cam.exe" (
    echo  NOTE: the old ANDY Cam - the one with the Lenses - is installed in Program Files.
    echo  Both use the same "ANDY Cam" camera; from now on it is fed by the new one.
    echo  If you uninstall the old one later, run "Register camera" in the Start menu afterwards.
    echo.
)

rem ---- MSYS2: the compiler and Qt --------------------------------------------------------
set "MSYS="
if exist "C:\msys64\usr\bin\bash.exe" set "MSYS=C:\msys64"
if not defined MSYS if exist "%HERE%tools\msys64\usr\bin\bash.exe" set "MSYS=%HERE%tools\msys64"
if not defined MSYS call :get_msys || goto :failed
echo  MSYS2: %MSYS%

set "MSYSTEM=UCRT64"
set "CHERE_INVOKING=1"
set "MSYS2_PATH_TYPE=minimal"
"%MSYS%\usr\bin\bash.exe" -lc "./build.sh"
if errorlevel 1 goto :failed

rem ---- Install ---------------------------------------------------------------------------
echo.
echo  Installing in %INSTALL%
taskkill /im "ANDY Cam.exe" /f >nul 2>&1
timeout /t 1 /nobreak >nul
robocopy "%HERE%dist\ANDY Cam" "%INSTALL%" /MIR /NJH /NJS /NFL /NDL /NP >nul
if errorlevel 8 (
    echo  Could not copy the files to %INSTALL%
    goto :failed
)

echo  Registering the "ANDY Cam" camera - Windows asks for permission...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%INSTALL%\register-camera.bat' -Verb RunAs -Wait"
reg query "HKCR\CLSID\%CLSID%\InprocServer32" /ve 2>nul | find /i "%INSTALL%" >nul
if errorlevel 1 (
    echo  WARNING: the camera is not registered. Run "Register camera" from the Start menu,
    echo  or "%INSTALL%\register-camera.bat" with right-click, Run as administrator.
) else (
    echo  Camera registered: OBS can use "ANDY Cam" as a video capture device.
)

if defined CI_MODE goto :done

echo  Shortcuts on the desktop and in the Start menu
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$s = New-Object -ComObject WScript.Shell; $menu = [Environment]::GetFolderPath('Programs') + '\ANDY Cam';" ^
  "New-Item -ItemType Directory -Force -Path $menu | Out-Null;" ^
  "foreach ($p in @(([Environment]::GetFolderPath('Desktop') + '\ANDY Cam.lnk'), ($menu + '\ANDY Cam.lnk'))) {" ^
  "  $l = $s.CreateShortcut($p); $l.TargetPath = '%INSTALL%\ANDY Cam.exe'; $l.WorkingDirectory = '%INSTALL%'; $l.Save() }" ^
  "$l = $s.CreateShortcut($menu + '\Register camera.lnk'); $l.TargetPath = '%INSTALL%\register-camera.bat'; $l.Save();" ^
  "$l = $s.CreateShortcut($menu + '\Uninstall ANDY Cam.lnk'); $l.TargetPath = '%INSTALL%\uninstall.bat'; $l.Save()"

:done
echo.
echo  ========================================
echo    Done. ANDY Cam is installed.
echo  ========================================
type "%HERE%build\check.txt" 2>nul
echo.
if defined CI_MODE exit /b 0
start "" "%INSTALL%\ANDY Cam.exe"
pause
exit /b 0

:get_msys
echo  Downloading MSYS2 - the compiler and Qt come with it...
if not exist "%HERE%tools" mkdir "%HERE%tools"
curl.exe -fL --retry 4 -o "%HERE%tools\msys2-base.sfx.exe" https://github.com/msys2/msys2-installer/releases/latest/download/msys2-base-x86_64-latest.sfx.exe
if errorlevel 1 exit /b 1
"%HERE%tools\msys2-base.sfx.exe" -y -o"%HERE%tools"
if errorlevel 1 exit /b 1
del "%HERE%tools\msys2-base.sfx.exe"
set "MSYS=%HERE%tools\msys64"
rem The first start sets MSYS2 up; then it updates itself, which takes two rounds.
"%MSYS%\usr\bin\bash.exe" -lc "true"
"%MSYS%\usr\bin\bash.exe" -lc "pacman --noconfirm -Syuu"
"%MSYS%\usr\bin\bash.exe" -lc "pacman --noconfirm -Syuu"
exit /b 0

:failed
echo.
echo  ========================================
echo    The build failed: see the messages above.
echo  ========================================
if not defined CI_MODE pause
exit /b 1
