@echo off
rem Removes ANDY Cam (and the older SnapKam) from this PC entirely:
rem program, virtual camera, settings, Lenses imported into ANDY Cam, caches, shortcuts.
rem The Snap Camera folders and their Lenses are NOT touched.
rem Run it with a right-click > "Run as administrator".

net session >nul 2>&1
if errorlevel 1 (
    echo Run this file as administrator: right-click ^> Run as administrator.
    pause
    exit /b 1
)

echo Closing ANDY Cam...
taskkill /f /im "ANDY Cam.exe" >nul 2>&1
taskkill /f /im snapkam.exe >nul 2>&1
timeout /t 2 /nobreak >nul

echo Removing the virtual camera...
for %%D in ("%ProgramFiles%\ANDY Cam" "%ProgramFiles%\SnapKam" "%LOCALAPPDATA%\Programs\ANDY Cam") do (
    if exist "%%~D\andycam-camera64.dll" "%WINDIR%\System32\regsvr32.exe" /s /u "%%~D\andycam-camera64.dll"
    if exist "%%~D\andycam-camera32.dll" "%WINDIR%\SysWOW64\regsvr32.exe" /s /u "%%~D\andycam-camera32.dll"
    if exist "%%~D\snapkam-camera64.dll" "%WINDIR%\System32\regsvr32.exe" /s /u "%%~D\snapkam-camera64.dll"
    if exist "%%~D\snapkam-camera32.dll" "%WINDIR%\SysWOW64\regsvr32.exe" /s /u "%%~D\snapkam-camera32.dll"
)

echo Removing the program...
rmdir /s /q "%ProgramFiles%\ANDY Cam" 2>nul
rmdir /s /q "%ProgramFiles%\SnapKam" 2>nul
rmdir /s /q "%LOCALAPPDATA%\Programs\ANDY Cam" 2>nul

echo Removing settings, imported Lenses and caches...
rmdir /s /q "%LOCALAPPDATA%\ANDY Cam" 2>nul
rmdir /s /q "%LOCALAPPDATA%\SnapKam" 2>nul
rmdir /s /q "%LOCALAPPDATA%\snapkam" 2>nul
rmdir /s /q "%APPDATA%\ANDY Cam" 2>nul
rmdir /s /q "%APPDATA%\SnapKam" 2>nul
reg delete "HKCU\Software\ANDY Cam" /f >nul 2>&1
reg delete "HKCU\Software\snapkam" /f >nul 2>&1
reg delete "HKCU\Software\snapcam\native" /f >nul 2>&1

echo Removing shortcuts and the Windows uninstall entry...
del /f /q "%ProgramData%\Microsoft\Windows\Start Menu\Programs\ANDY Cam.lnk" 2>nul
rmdir /s /q "%APPDATA%\Microsoft\Windows\Start Menu\Programs\ANDY Cam" 2>nul
del /f /q "%ProgramData%\Microsoft\Windows\Start Menu\Programs\SnapKam.lnk" 2>nul
del /f /q "%PUBLIC%\Desktop\ANDY Cam.lnk" 2>nul
del /f /q "%PUBLIC%\Desktop\SnapKam.lnk" 2>nul
del /f /q "%USERPROFILE%\Desktop\ANDY Cam.lnk" 2>nul
del /f /q "%USERPROFILE%\Desktop\SnapKam.lnk" 2>nul
reg delete "HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\ANDY Cam" /f >nul 2>&1
reg delete "HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\SnapKam" /f >nul 2>&1

echo.
echo Done: ANDY Cam is gone. Restart OBS so it forgets the camera.
pause
