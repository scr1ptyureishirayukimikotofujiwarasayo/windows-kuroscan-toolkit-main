@echo off
setlocal enabledelayedexpansion
:: ============================================================
::  ISO Customization Toolkit - Cleanup
::  Clears everything the toolkit leaves behind so you can start
::  fresh (and so the repo stays clean for git):
::    - leftover DISM/WIM mounts (discarded)
::    - orphaned offline registry hives
::    - work directories (Work\ and C:\ISOToolkit)
::    - logs (toolkit_log.txt, ErrorLogs\)
::    - backup ISOs (ISOBackup\)
::    - downloaded oscdimg.exe (Oscdimg\) and temp build logs
::    - exported WIM/SWM scratch files
::
::  Manually placed source ISOs are NOT removed.
::  Built output ISOs are only removed if you confirm.
:: ============================================================
title ISO Customization Toolkit - Cleanup

:: --- Self-elevate to Administrator (DISM cleanup needs it) ---
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator privileges...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
    exit /b
)

set "ROOT=%~dp0"
cd /d "%ROOT%"

echo ============================================================
echo   ISO Customization Toolkit - Cleanup
echo ============================================================
echo.
echo   This removes ALL toolkit work files:
echo     Mounts   Registry hives   Work dirs
echo     Logs     Backup ISOs      oscdimg cache
echo.
echo   Source ISOs are NOT touched. Output ISOs ask first.
echo.
choice /C YN /M "  Proceed with cleanup"
if errorlevel 2 goto :cancel

echo.
echo  [1/7] Unloading orphaned offline registry hives ...
for %%h in (zT_S zT_Y zT_U zT_D zWR_S zWR_Y) do (
    reg query "HKLM\%%h" >nul 2>&1
    if not errorlevel 1 (
        reg unload "HKLM\%%h" >nul 2>&1
        if not errorlevel 1 (
            echo    Unloaded HKLM\%%h
        ) else (
            echo    [!] Could not unload HKLM\%%h - may need a reboot
        )
    )
)
echo    Hive check done.

echo.
echo  [2/7] Stopping lingering tool processes ...
taskkill /f /im dism.exe     /t >nul 2>&1
taskkill /f /im dismhost.exe /t >nul 2>&1
taskkill /f /im wimserv.exe  /t >nul 2>&1
timeout /t 2 /nobreak >nul
echo    Processes stopped.

echo.
echo  [3/7] Discarding leftover DISM/WIM mounts ...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-WindowsImage -Mounted -EA SilentlyContinue | ForEach-Object { Write-Host ('   Discarding: ' + $_.Path); Dismount-WindowsImage -Path $_.Path -Discard -EA SilentlyContinue | Out-Null }" 2>nul
for %%d in (
    "%ROOT%Work\mount"
    "%ROOT%Work\repair\mount"
    "%ROOT%Work\repair_donor\mount"
    "%ROOT%Work\feat_donor\mount"
    "%ROOT%Work\winre_donor\mount"
    "%ROOT%Work\donor\mount"
    "C:\ISOToolkit\mount"
    "C:\ISOToolkit\repair"
    "C:\ISOToolkit\repair_donor\mount"
    "C:\ISOToolkit\feat_donor\mount"
    "C:\ISOToolkit\winre_donor\mount"
    "C:\ISOToolkit\donor\mount"
) do (
    if exist "%%~d" dism /unmount-image /mountdir:"%%~d" /discard >nul 2>&1
)
echo    Mount discard pass done.

echo.
echo  [4/7] Running DISM cleanup cycle ...
dism /cleanup-mountpoints >nul 2>&1
dism /cleanup-wim >nul 2>&1
echo    DISM cleanup done.

echo.
echo  [5/7] Clearing logs and work directories ...
if exist "toolkit_log.txt" (del /f /q "toolkit_log.txt" 2>nul & echo    Removed toolkit_log.txt)
if exist "ErrorLogs"       (rd  /s /q "ErrorLogs"       2>nul & echo    Removed ErrorLogs\)
for %%d in ("Work" "C:\ISOToolkit") do (
    if exist "%%~d" (
        rd /s /q "%%~d" 2>nul
        if exist "%%~d" (
            icacls "%%~d" /grant *S-1-5-32-544:F /c /q >nul 2>&1
            rd /s /q "%%~d" 2>nul
        )
        if exist "%%~d" (
            echo    [!] %%~d is still locked - reboot and re-run
        ) else (
            echo    Removed %%~d\
        )
    )
)
:: oscdimg temp build logs
for %%f in ("%TEMP%\isotoolkit_osc_*.log") do if exist "%%~f" del /f /q "%%~f" 2>nul
echo    Logs and work dirs cleared.

echo.
echo  [6/7] Clearing backups, oscdimg cache, and WIM scratch ...
if exist "ISOBackup" (rd /s /q "ISOBackup" 2>nul & echo    Removed ISOBackup\)
if exist "Oscdimg"   (rd /s /q "Oscdimg"   2>nul & echo    Removed Oscdimg\)
for %%f in ("exported.wim" "optimized.wim" "install.swm" "install*.swm") do (
    if exist "%%~f" (del /f /q "%%~f" 2>nul & echo    Removed %%~f)
)
echo    Backups and scratch cleared.

echo.
echo  [7/7] Output ISOs ...
set "any_iso=0"
for %%f in ("*.iso") do if exist "%%~f" set "any_iso=1"
if "!any_iso!"=="0" (
    echo    No output ISOs found - already clean
    goto :done
)
echo    Output ISOs in this folder:
for %%f in ("*.iso") do if exist "%%~f" echo      - %%~nxf
echo.
choice /C YN /M "    Remove these output ISOs too"
if errorlevel 2 goto :done
for %%f in ("*.iso") do (
    if exist "%%~f" (del /f /q "%%~f" 2>nul & echo    Removed %%~nxf)
)

:done
echo.
echo  ============================================================
echo    Cleanup complete. The toolkit is ready for a fresh run.
echo  ============================================================
echo.
pause
exit /b 0

:cancel
echo.
echo  Cleanup cancelled. No files were removed.
pause
exit /b 0
