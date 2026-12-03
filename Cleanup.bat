@echo off
setlocal enabledelayedexpansion
:: ============================================================
::  Windows ISO Toolkit - Full Cleanup
::  Clears all leftover ISOs, temp folders, logs, mounts,
::  orphaned registry hives, DISM scratch, and work directories
::  created by:
::    - isoDebloater.ps1
::    - rintechtoolkit\isoToolkit.ps1
::    - BakuretsuClean\WindowsUltraDebloater.ps1
:: ============================================================
title ISO Toolkit Cleanup
set "TOOLKIT=%~dp0"
cd /d "%TOOLKIT%"

echo ============================================================
echo   Windows ISO Toolkit - Full Cleanup
echo ============================================================
echo.
echo   Removes ALL work files created by the toolkit and its tools:
echo     Mounts  ^ Orphaned registry hives  ^ Work directories
echo     Logs    ^ Backup ISOs              ^ Output ISOs
echo     Transcripts  ^ ADK downloads       ^ DISM scratch files
echo.
echo   [!] Manually placed source ISOs are NOT removed.
echo.
choice /C YN /M "  Proceed with full cleanup"
if errorlevel 2 goto :cancel
if errorlevel 1 goto :clean
goto :cancel

:clean
echo.
echo  [1/13] Unloading orphaned offline registry hives ...
:: If a previous run crashed with loaded offline hives (z*/x* prefixes),
:: they stay locked in the registry and prevent directory deletion.
for %%h in (zCOMPONENTS zDEFAULT zNTUSER zSOFTWARE zSYSTEM zCBS_SOFTWARE
            xDEFAULT xNTUSER xSOFTWARE xSYSTEM
            zHEALTH_SOFTWARE zHEALTH_SYSTEM zHEALTH_DEFAULT
            zHEALTH_COMPONENTS zHEALTH_SAM zHEALTH_SECURITY) do (
    reg query "HKLM\%%h" >nul 2>&1
    if not errorlevel 1 (
        reg unload "HKLM\%%h" >nul 2>&1
        if not errorlevel 1 (
            echo    Unloaded HKLM\%%h
        ) else (
            echo    [!] Could not unload HKLM\%%h - may need reboot
        )
    )
)
echo    Registry hive check done.

echo.
echo  [2/13] Stopping lingering tool processes ...
taskkill /f /im dism.exe    /t 2>nul
taskkill /f /im dismhost.exe /t 2>nul
taskkill /f /im wimserv.exe  /t 2>nul
taskkill /f /im TiWorker.exe /t 2>nul
taskkill /f /im robocopy.exe /t 2>nul
echo    Processes stopped.
timeout /t 2 /nobreak >nul

echo.
echo  [3/13] Discarding ALL leftover DISM/WIM mounts ...
:: Discover and discard every currently mounted image using PowerShell
echo    Scanning for mounted Windows images...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "Get-WindowsImage -Mounted -EA SilentlyContinue | ForEach-Object { Write-Host ('   Discarding: ' + $_.Path); Dismount-WindowsImage -Path $_.Path -Discard -EA SilentlyContinue | Out-Null }" 2>nul
:: Also target known mount paths explicitly (handles partial mounts not in PS list)
for %%d in (
    "C:\WIDTemp\mountdir\installWIM"
    "C:\WIDTemp\mountdir\bootWIM"
    "C:\WIDTemp\mountdir\backupWIM"
    "C:\ISOToolkit\mount"
    "C:\ISOToolkit\repair"
    "C:\ISOToolkit\repair_donor\mount"
    "C:\ISOToolkit\feat_donor\mount"
    "C:\ISOToolkit\winre_donor\mount"
    "C:\ISOToolkit\donor\mount"
    "%TOOLKIT%rintechtoolkit\Work\mount"
    "%TOOLKIT%rintechtoolkit\Work\repair\mount"
    "%TOOLKIT%rintechtoolkit\Work\repair_donor\mount"
    "%TOOLKIT%rintechtoolkit\Work\feat_donor\mount"
    "%TOOLKIT%rintechtoolkit\Work\winre_donor\mount"
    "%TOOLKIT%rintechtoolkit\Work\donor\mount"
) do (
    if exist "%%~d" (
        dism /unmount-image /mountdir:"%%~d" /discard >nul 2>&1
    )
)
echo    Mount discard pass done.

echo.
echo  [4/13] Running DISM full cleanup cycle ...
echo    Running dism /cleanup-wim ...
dism /cleanup-wim >nul 2>&1
echo    Running dism /cleanup-mountpoints ...
dism /cleanup-mountpoints >nul 2>&1
echo    DISM cleanup cycle done.

echo.
echo  [5/13] Clearing DISM scratch and log files ...
if exist "C:\Windows\Logs\DISM\dism.log" (
    del /f /q "C:\Windows\Logs\DISM\dism.log" 2>nul
    echo    Cleared C:\Windows\Logs\DISM\dism.log
)
for /d %%d in ("C:\Windows\TEMP\*dism*" "C:\Windows\TEMP\*wim*" "%TEMP%\*dism*") do (
    if exist "%%~d" (rd /s /q "%%~d" 2>nul)
)
echo    DISM scratch cleared.

echo.
echo  [6/13] Clearing all logs and transcripts ...
:: --- Main debloater ---
if exist "logs\script_log.txt"   (del /f /q "logs\script_log.txt"   2>nul & echo    Removed logs\script_log.txt)
if exist "logs\crash.log"        (del /f /q "logs\crash.log"        2>nul & echo    Removed logs\crash.log)
if exist "logs\.checkpoint.json" (del /f /q "logs\.checkpoint.json" 2>nul & echo    Removed logs\.checkpoint.json)
if exist "logs\ErrorLogs"        (rd  /s /q "logs\ErrorLogs"        2>nul & echo    Removed logs\ErrorLogs\)
:: Summary files are inside ErrorLogs, handled above.

:: --- Rintechtoolkit ---
if exist "rintechtoolkit\toolkit_log.txt" (
    del /f /q "rintechtoolkit\toolkit_log.txt" 2>nul
    echo    Removed rintechtoolkit\toolkit_log.txt
)
if exist "rintechtoolkit\ErrorLogs" (
    rd /s /q "rintechtoolkit\ErrorLogs" 2>nul
    echo    Removed rintechtoolkit\ErrorLogs\
)

:: --- BakuretsuClean (mirrors BakuretsuClean\cleanup.bat) ---
:: Transcripts only. changes-*.json change logs are KEPT so -Revert still works.
:: Run "BakuretsuClean\cleanup.bat /all" to delete the change logs too.
set "BC_LOCAL_LOGS=BakuretsuClean\logs"
set "BC_PD_LOGS=%ProgramData%\BakuretsuClean\logs"
if exist "%BC_LOCAL_LOGS%" (
    del /f /q "%BC_LOCAL_LOGS%\*.log" 2>nul
    echo    Cleared BakuretsuClean\logs\ transcripts (change logs kept)
)
if exist "%BC_PD_LOGS%" (
    del /f /q "%BC_PD_LOGS%\*.log" 2>nul
    echo    Cleared %BC_PD_LOGS%\ transcripts (change logs kept)
) else (
    echo    No %BC_PD_LOGS% directory found.
)
if exist "BakuretsuClean" (
    for /r "BakuretsuClean" %%f in (*.reg) do (
        del /f /q "%%f" 2>nul
    )
)

:: --- PowerShell transcript temp files ---
for %%f in ("%TEMP%\transcript_*.txt") do (
    if exist "%%~f" (del /f /q "%%~f" 2>nul)
)
echo    Cleared PowerShell transcripts.

echo.
echo  [7/13] Clearing ALL work directories ...

:: --- Main debloater: C:\WIDTemp ---
if exist "C:\WIDTemp" (
    rd /s /q "C:\WIDTemp" 2>nul
    if exist "C:\WIDTemp" (
        icacls "C:\WIDTemp" /grant *S-1-5-32-544:F /c /q >nul 2>&1
        rd /s /q "C:\WIDTemp" 2>nul
    )
    if exist "C:\WIDTemp" (
        echo    [!] C:\WIDTemp is still locked - reboot and re-run
    ) else (
        echo    Removed C:\WIDTemp\
    )
) else (
    echo    C:\WIDTemp   - already clean
)

:: --- Rintechtoolkit: C:\ISOToolkit ---
if exist "C:\ISOToolkit" (
    rd /s /q "C:\ISOToolkit" 2>nul
    if exist "C:\ISOToolkit" (
        icacls "C:\ISOToolkit" /grant *S-1-5-32-544:F /c /q >nul 2>&1
        rd /s /q "C:\ISOToolkit" 2>nul
    )
    if exist "C:\ISOToolkit" (
        echo    [!] C:\ISOToolkit is still locked - reboot and re-run
    ) else (
        echo    Removed C:\ISOToolkit\
    )
) else (
    echo    C:\ISOToolkit - already clean
)

:: --- Rintechtoolkit: rintechtoolkit\Work (alternate work dir) ---
if exist "rintechtoolkit\Work" (
    rd /s /q "rintechtoolkit\Work" 2>nul
    if exist "rintechtoolkit\Work" (
        icacls "rintechtoolkit\Work" /grant *S-1-5-32-544:F /c /q >nul 2>&1
        rd /s /q "rintechtoolkit\Work" 2>nul
    )
    if exist "rintechtoolkit\Work" (
        echo    [!] rintechtoolkit\Work is still locked - reboot and re-run
    ) else (
        echo    Removed rintechtoolkit\Work\
    )
) else (
    echo    rintechtoolkit\Work - already clean
)

:: --- Any stale donor/repair subdirs left at C:\ISOToolkit level ---
for %%d in (
    "C:\ISOToolkit\iso"  "C:\ISOToolkit\donor"
    "C:\ISOToolkit\repair"  "C:\ISOToolkit\repair_donor"
    "C:\ISOToolkit\feat_donor"  "C:\ISOToolkit\winre_donor"
    "C:\ISOToolkit\drivers_export"
) do (
    if exist "%%~d" (rd /s /q "%%~d" 2>nul & echo    Removed %%~d)
)

:: --- BakuretsuClean work directories (if any) ---
for %%d in ("BakuretsuClean\Work" "BakuretsuClean\iso" "BakuretsuClean\mount" "C:\Temp\Windows10Debloater") do (
    if exist "%%~d" (rd /s /q "%%~d" 2>nul & echo    Removed %%~d)
)

echo.
echo  [8/13] Clearing all backup ISO directories ...
if exist "ISOBackup" (
    rd /s /q "ISOBackup" 2>nul
    echo    Removed ISOBackup\
)
if exist "rintechtoolkit\ISOBackup" (
    rd /s /q "rintechtoolkit\ISOBackup" 2>nul
    echo    Removed rintechtoolkit\ISOBackup\
)
if exist "BakuretsuClean\ISOBackup" (
    rd /s /q "BakuretsuClean\ISOBackup" 2>nul
    echo    Removed BakuretsuClean\ISOBackup\
)

echo.
echo  [9/13] Clearing cached ADK / oscdimg downloads ...
if exist "ADKDownload" (
    rd /s /q "ADKDownload" 2>nul
    echo    Removed ADKDownload\
)
for %%f in (*.cab) do (
    if not "%%f"=="Windows.cab" (del /f /q "%%f" 2>nul)
)

echo.
echo  [10/13] Clearing temp folder leftovers ...
for /d %%d in (
    "%TEMP%\mountdir*"
    "%TEMP%\*toolkit*"
    "%TEMP%\*debloat*"
    "%TEMP%\*WIMTemp*"
    "%TEMP%\*repair_donor*"
    "%TEMP%\*feat_donor*"
) do (
    if exist "%%~d" (rd /s /q "%%~d" 2>nul & echo    Removed %%~nxd)
)
for %%f in (
    "%TEMP%\toolkit_*.reg"
    "%TEMP%\transcript_*.txt"
    "%TEMP%\test_*.ps1"
    "%TEMP%\opencode\*.ps1"
    "%TEMP%\opencode\*.log"
    "%TEMP%\opencode\*.txt"
) do (
    if exist "%%~f" (del /f /q "%%~f" 2>nul)
)
echo    Temp folder cleared.

echo.
echo  [11/13] Clearing Windows Update download cache ...
if exist "C:\Windows\SoftwareDistribution\Download" (
    rd /s /q "C:\Windows\SoftwareDistribution\Download" 2>nul
    echo    Cleared Windows Update download cache
) else (
    echo    WU cache - already clean
)

echo.
echo  [12/13] Clearing output directory ...
if exist "output" (
    rd /s /q "output" 2>nul
    echo    Removed output\
) else (
    echo    output\ - already clean
)

echo.
echo  [13/13] Removing output WIM and ISO files ...
:: --- Exported WIM files (rintechtoolkit output) ---
for %%f in (
    "rintechtoolkit\exported.wim"
    "rintechtoolkit\optimized.wim"
    "rintechtoolkit\install.swm"
    "rintechtoolkit\install*.swm"
) do (
    if exist "%%~f" (
        del /f /q "%%~f" 2>nul
        echo    Removed %%~f
    )
)

:: --- Output ISOs from all tool directories ---
set "any_iso=0"
for %%f in ("*.iso" "rintechtoolkit\*.iso" "BakuretsuClean\*.iso") do (
    if exist "%%~f" (set "any_iso=1")
)
if "!any_iso!"=="0" (
    echo    No output ISOs found - already clean
    goto :alldone
)

echo.
echo   Output ISOs found:
for %%f in ("*.iso" "rintechtoolkit\*.iso" "BakuretsuClean\*.iso") do (
    if exist "%%~f" (echo     - %%~f)
)
echo.
choice /C YN /M "   Remove all listed output ISOs"
if errorlevel 2 goto :alldone
for %%f in ("*.iso" "rintechtoolkit\*.iso" "BakuretsuClean\*.iso") do (
    if exist "%%~f" (
        del /f /q "%%~f" 2>nul
        echo    Removed %%~nxf
    )
)

:alldone
echo.
echo  ============================================================
echo    Cleanup complete.
echo    - All mounts discarded and orphaned hives unloaded
echo    - All work dirs, logs, transcripts, and backups cleared
echo    - ADK cache, DISM scratch, and WU cache cleared
echo    The toolkit is ready for a completely fresh run.
echo  ============================================================
echo.
pause
exit /b 0

:cancel
echo.
echo  Cleanup cancelled. No files were removed.
pause
exit /b 0
