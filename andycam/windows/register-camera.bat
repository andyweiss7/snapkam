@echo off
rem Registers the "ANDY Cam" camera that OBS sees. Needs administrator rights.
net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
regsvr32 /s "%~dp0andycam-camera64.dll"
if errorlevel 1 (
    echo The camera could not be registered.
    pause
    exit /b 1
)
exit /b 0
