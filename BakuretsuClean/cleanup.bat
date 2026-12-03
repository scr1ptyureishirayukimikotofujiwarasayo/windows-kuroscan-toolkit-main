@echo off
setlocal
set "LOCAL_LOGS=%~dp0logs"
set "PD_LOGS=%ProgramData%\BakuretsuClean\logs"
set "ERRS=0"

echo ============================================
echo  BakuretsuClean - Cleanup
echo ============================================
echo.
echo Removes transcript logs and scoped .reg backups.
echo Change logs (changes-*.json) and .reverted archives are kept so -Revert still works.
echo Run "cleanup.bat /all" to delete change logs too.
echo.

if exist "%LOCAL_LOGS%" (
    del /f /q "%LOCAL_LOGS%\*.log" >nul 2>&1
    if errorlevel 1 (
        echo [!] Could not delete some local transcript logs.
        set "ERRS=1"
    ) else (
        echo Cleared local transcript logs.
    )
) else (
    echo No local log directory found.
)

if exist "%PD_LOGS%" (
    del /f /q "%PD_LOGS%\*.log" >nul 2>&1
    if errorlevel 1 (
        echo [!] Could not delete some ProgramData transcript logs.
        set "ERRS=1"
    ) else (
        echo Cleared ProgramData transcript logs.
    )
) else (
    echo No ProgramData log directory found.
)

if exist "%LOCAL_LOGS%" del /f /q "%LOCAL_LOGS%\*.reg" >nul 2>&1
if exist "%PD_LOGS%" del /f /q "%PD_LOGS%\*.reg" >nul 2>&1
echo Removed .reg backups from BakuretsuClean log folders.

if /i "%~1"=="/all" (
    if exist "%LOCAL_LOGS%" (
        del /f /q "%LOCAL_LOGS%\changes-*.json" >nul 2>&1
        if errorlevel 1 (
            echo [!] Could not delete local change logs.
            set "ERRS=1"
        )
    )
    if exist "%PD_LOGS%" (
        del /f /q "%PD_LOGS%\changes-*.json" >nul 2>&1
        if errorlevel 1 (
            echo [!] Could not delete ProgramData change logs.
            set "ERRS=1"
        )
    )
    if exist "%LOCAL_LOGS%" del /f /q "%LOCAL_LOGS%\changes-*.json.reverted" >nul 2>&1
    if exist "%PD_LOGS%" del /f /q "%PD_LOGS%\changes-*.json.reverted" >nul 2>&1
    echo Deleted change logs and reverted archives. Revert history is gone.
)

echo.
if "%ERRS%"=="0" (echo Cleanup complete.) else (echo Cleanup finished with errors.)
pause
