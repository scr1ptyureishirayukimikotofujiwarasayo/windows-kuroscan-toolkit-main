@echo off
setlocal
cd /d "%~dp0"

echo ============================================
echo  BakuretsuClean - Live Windows Debloater
echo ============================================
echo.
echo The script will request Administrator rights if needed.
echo Press Ctrl+C now to cancel.
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0WindowsUltraDebloater.ps1" %*
set "RC=%ERRORLEVEL%"

echo.
if "%RC%"=="0" (
    echo Result: success.
) else if "%RC%"=="1" (
    echo Result: finished with failures - check the log.
) else if "%RC%"=="2" (
    echo Result: cancelled.
) else (
    echo Result: unexpected exit code.
)
echo Finished with exit code %RC%.
pause
exit /b %RC%
