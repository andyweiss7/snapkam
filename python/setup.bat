@echo off
rem Sets up ANDY Cam (Python) once: its own Python environment, the packages, the face models.
cd /d "%~dp0"
where py >nul 2>&1
if errorlevel 1 (
    echo Python is not installed. Install Python 3.12 from https://www.python.org/downloads/
    echo and tick "Add python.exe to PATH" in the installer, then run setup.bat again.
    pause
    exit /b 1
)
if not exist .venv (
    py -3.12 -m venv .venv 2>nul || py -3 -m venv .venv
)
.venv\Scripts\python -m pip install --upgrade pip
.venv\Scripts\python -m pip install -r requirements.txt
if errorlevel 1 (
    echo The packages did not install. Python 3.12 is the safest version.
    pause
    exit /b 1
)
if not exist models\2d106det.onnx powershell -NoProfile -ExecutionPolicy Bypass -File get-models.ps1
if not exist models\det_500m.onnx powershell -NoProfile -ExecutionPolicy Bypass -File get-models.ps1
echo.
echo Ready. Start ANDY Cam with run.bat
pause
