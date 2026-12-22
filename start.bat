@echo off
setlocal EnableExtensions
title Verita - Launcher
cd /d "%~dp0"
color 0b

echo ================================================================
echo    VERITA  -  Financial Crime ^& Compliance Intelligence
echo ================================================================
echo.

:: ---------------------------------------------------------------
:: 1) Prerequisites
:: ---------------------------------------------------------------
echo [1/6] Checking prerequisites...

where python >nul 2>&1
if errorlevel 1 (
  color 0c
  echo   [ERROR] Python was not found on PATH.
  echo           Install Python 3.10+ from https://www.python.org/downloads/
  echo           and tick "Add Python to PATH" during setup.
  echo.
  pause
  exit /b 1
)
for /f "tokens=*" %%v in ('python --version 2^>^&1') do echo   - %%v

where node >nul 2>&1
if errorlevel 1 (
  color 0c
  echo   [ERROR] Node.js was not found on PATH.
  echo           Install Node.js 18+ from https://nodejs.org/
  echo.
  pause
  exit /b 1
)
for /f "tokens=*" %%v in ('node --version 2^>^&1') do echo   - Node.js %%v
echo.

:: ---------------------------------------------------------------
:: 2) Backend dependencies (Python virtual environment).
::    A stamp file records the requirements.txt that was installed;
::    if requirements.txt changed since, we re-install instead of
::    silently running with stale packages.
:: ---------------------------------------------------------------
set "REQ_STAMP=.venv\requirements.stamp"
if not exist ".venv\Scripts\python.exe" (
  echo [2/6] First run: creating Python environment and installing backend deps...
  echo       ^(this can take a couple of minutes - grab a coffee^)
  python -m venv .venv
  if errorlevel 1 ( color 0c & echo   [ERROR] Could not create virtual environment. & pause & exit /b 1 )
  ".venv\Scripts\python.exe" -m pip install --upgrade pip >nul 2>&1
  ".venv\Scripts\python.exe" -m pip install -r backend\requirements.txt
  if errorlevel 1 ( color 0c & echo   [ERROR] Backend dependency install failed. & pause & exit /b 1 )
  copy /y "backend\requirements.txt" "%REQ_STAMP%" >nul
  echo   - Backend dependencies installed.
) else (
  fc /b "backend\requirements.txt" "%REQ_STAMP%" >nul 2>&1
  if errorlevel 1 (
    echo [2/6] requirements.txt changed since last run - updating backend deps...
    ".venv\Scripts\python.exe" -m pip install -r backend\requirements.txt
    if errorlevel 1 ( color 0c & echo   [ERROR] Backend dependency update failed. & pause & exit /b 1 )
    copy /y "backend\requirements.txt" "%REQ_STAMP%" >nul
    echo   - Backend dependencies updated.
  ) else (
    echo [2/6] Backend environment up to date.
  )
)
echo.

:: ---------------------------------------------------------------
:: 3) Frontend dependencies (npm) - same stamp idea, keyed on
::    package-lock.json so a changed dependency tree triggers install.
:: ---------------------------------------------------------------
set "NPM_STAMP=frontend\node_modules\.verita-lock.stamp"
if not exist "frontend\node_modules" (
  echo [3/6] First run: installing frontend deps with npm...
  pushd frontend
  call npm install
  if errorlevel 1 ( color 0c & echo   [ERROR] Frontend dependency install failed. & popd & pause & exit /b 1 )
  popd
  copy /y "frontend\package-lock.json" "%NPM_STAMP%" >nul
  echo   - Frontend dependencies installed.
) else (
  fc /b "frontend\package-lock.json" "%NPM_STAMP%" >nul 2>&1
  if errorlevel 1 (
    echo [3/6] package-lock.json changed since last run - updating frontend deps...
    pushd frontend
    call npm install
    if errorlevel 1 ( color 0c & echo   [ERROR] Frontend dependency update failed. & popd & pause & exit /b 1 )
    popd
    copy /y "frontend\package-lock.json" "%NPM_STAMP%" >nul
    echo   - Frontend dependencies updated.
  ) else (
    echo [3/6] Frontend packages up to date.
  )
)
echo.

:: ---------------------------------------------------------------
:: 4) Clean slate: stop ANY previous Verita sessions so we never
::    stack duplicate servers or fight over ports 8000 / 5173.
::    Matching by the PROJECT PATH in each process's command line also
::    catches orphaned "uvicorn --reload" workers that closing the
::    window leaves behind holding the port (the bug that made a plain
::    restart silently keep serving the OLD code).
:: ---------------------------------------------------------------
echo [4/6] Stopping any previous Verita sessions...
set "ROOT=%~dp0"
:: close old launcher-spawned server windows (this launcher is NOT matched)
taskkill /FI "WINDOWTITLE eq Verita Backend*"  /T /F >nul 2>&1
taskkill /FI "WINDOWTITLE eq Verita Frontend*" /T /F >nul 2>&1
:: kill any python/node process whose command line points into THIS project folder
:: (catches orphaned reload workers + their spawned children), then free the ports.
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$r=('%ROOT%').ToLower(); Get-CimInstance Win32_Process | Where-Object { ($_.Name -in 'python.exe','pythonw.exe','node.exe') -and $_.CommandLine -and ($_.CommandLine.ToLower().Contains($r) -or $_.CommandLine -match 'app\.main:app') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; Get-NetTCPConnection -LocalPort 8000,5173 -State Listen -ErrorAction SilentlyContinue | Select-Object -Expand OwningProcess -Unique | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }" >nul 2>&1
"%SystemRoot%\System32\timeout.exe" /t 3 /nobreak >nul
echo   - Previous sessions cleared. Ports 8000 and 5173 are free.
echo.

:: ---------------------------------------------------------------
:: 5) Launch the TWO servers (each in its own window).
::    No DATABASE_URL is set, so the audit trail uses a zero-config
::    SQLite file. For real PostgreSQL, run "docker compose up" instead.
:: ---------------------------------------------------------------
echo [5/6] Starting the two servers...
start "Verita Backend  (http://localhost:8000)"  /d "%~dp0backend"  cmd /k "..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload"
start "Verita Frontend (http://localhost:5173)" /d "%~dp0frontend" cmd /k "npm run dev -- --port 5173 --strictPort"

echo   - Backend  : http://localhost:8000  (API docs at /docs)
echo   - Frontend : http://localhost:5173
echo.

:: ---------------------------------------------------------------
:: 6) VERIFY both servers are actually up before opening the browser.
::    The backend loads heavy ML libraries (xgboost / shap) plus the
::    trained risk model, so a cold start can take 30-60 seconds.
::    We poll /api/health until it answers instead of guessing.
:: ---------------------------------------------------------------
echo [6/6] Waiting for the backend to come up ^(ML libraries load on boot -
echo       a cold start can take up to a minute^)...

set /a BTRIES=0
:wait_backend
set /a BTRIES+=1
powershell -NoProfile -Command "try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 http://127.0.0.1:8000/api/health | Out-Null; exit 0 } catch { exit 1 }" >nul 2>&1
if not errorlevel 1 goto backend_up
if %BTRIES% GEQ 45 goto backend_fail
<nul set /p "=."
"%SystemRoot%\System32\timeout.exe" /t 2 /nobreak >nul
goto wait_backend

:backend_up
echo.
echo   - Backend is UP and healthy at http://localhost:8000/api/health
goto wait_frontend_start

:backend_fail
echo.
color 0c
echo   [ERROR] The backend did not answer on http://localhost:8000/api/health
echo           after ~2 minutes. Look at the "Verita Backend" window for the
echo           actual error (red traceback). Common causes:
echo             - a broken backend\.env value
echo             - another program holding port 8000
echo             - a failed dependency import (re-run this launcher to re-install)
echo.
echo   The frontend may still open, but the app will say "Backend unreachable"
echo   until the backend window shows "Application startup complete".
echo.
goto open_browser_anyway

:wait_frontend_start
set /a FTRIES=0
:wait_frontend
set /a FTRIES+=1
:: vite may bind IPv6-only ([::1]) - probe "localhost" so both stacks are tried
powershell -NoProfile -Command "try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 http://localhost:5173/ | Out-Null; exit 0 } catch { exit 1 }" >nul 2>&1
if not errorlevel 1 goto frontend_up
if %FTRIES% GEQ 20 goto frontend_fail
<nul set /p "=."
"%SystemRoot%\System32\timeout.exe" /t 2 /nobreak >nul
goto wait_frontend

:frontend_up
echo   - Frontend is UP at http://localhost:5173
goto open_browser

:frontend_fail
echo.
color 0c
echo   [ERROR] The Vite dev server did not answer on http://localhost:5173.
echo           Look at the "Verita Frontend" window for the actual error.
echo.

:open_browser_anyway
:open_browser
set "URL=http://localhost:5173/"
set "CHROME="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe"        set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"   set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe"        set "CHROME=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if defined CHROME (
  start "" "%CHROME%" "%URL%"
) else (
  echo   [note] Chrome not found in the usual place - opening default browser.
  start "" "chrome" "%URL%" || start "" "%URL%"
)

echo.
echo ================================================================
echo  Verita is running. Chrome should open at %URL%
echo  If not, visit %URL% yourself.
echo.
echo  To STOP everything: just run this start.bat again (it clears
echo  old sessions first), or close the two Verita server windows.
echo ================================================================
echo.
pause
endlocal
