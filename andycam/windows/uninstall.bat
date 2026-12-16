@echo off
rem Removes ANDY Cam: the camera, the shortcuts, the settings and this folder.
net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
set "APP=%~dp0"
set "APP=%APP:~0,-1%"
echo Removing ANDY Cam from %APP%
taskkill /im "ANDY Cam.exe" /f >nul 2>&1
timeout /t 1 /nobreak >nul
regsvr32 /s /u "%APP%\andycam-camera64.dll"
for /f "usebackq delims=" %%D in (`powershell -NoProfile -Command "[Environment]::GetFolderPath('Desktop')"`) do del "%%D\ANDY Cam.lnk" 2>nul
for /f "usebackq delims=" %%D in (`powershell -NoProfile -Command "[Environment]::GetFolderPath('Programs')"`) do rmdir /s /q "%%D\ANDY Cam" 2>nul
reg delete "HKCU\Software\ANDY Cam" /f >nul 2>&1
echo Done.
cd /d "%TEMP%"
start "" /b cmd /c "timeout /t 2 /nobreak >nul & rmdir /s /q "%APP%""
exit /b 0
