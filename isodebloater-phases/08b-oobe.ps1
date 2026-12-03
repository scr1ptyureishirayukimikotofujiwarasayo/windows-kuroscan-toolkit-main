# ============================================================
# OOBE BYPASS: Inject auto-bypass script into ISO
# ============================================================
if ($DoOOBEBypass) {
    Write-Host ("`n[INFO] Injecting OOBE bypass script into ISO...") -ForegroundColor Cyan
    Write-Log -msg "OOBE Bypass: injecting SetupComplete.cmd"

    $setupScriptsDir = "$installMountDir\Windows\Setup\Scripts"
    if (-not (Test-Path $setupScriptsDir -PathType Container)) { New-Item -ItemType Directory -Path $setupScriptsDir -Force | Out-Null }

    # SetupComplete.cmd - runs at the very end of Windows Setup, before OOBE
    # $DoOOBEPassword is optional and is not exposed by the menu or CLI yet; default it safely.
    $DoOOBEPassword = Get-Variable -Name DoOOBEPassword -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $DoOOBEPassword) { $DoOOBEPassword = "" }
    $oobePassword = if ($DoOOBEPassword) { $DoOOBEPassword } else { "" }
    $setupComplete = @'
@echo off
:: ============================================================
::  Auto-OOBE-Bypass - injected by Windows ISO Debloater
::  Creates local admin account and skips the OOBE wizard
:: ============================================================
title OOBE Bypass - Setting up local account...

echo [OOBE Bypass] Creating local administrator account...
net user Admin /add >nul 2>&1
net localgroup Administrators Admin /add >nul 2>&1
net user Admin /active:yes >nul 2>&1

:: Safety check: verify the Admin account was actually created before
:: disabling OOBE tasks. If user creation failed, fall back to normal OOBE
:: so the user can create an account interactively instead of being locked out.
net user Admin >nul 2>&1
if errorlevel 1 (
    echo [OOBE Bypass] WARNING: Admin account creation failed - keeping OOBE intact.
    exit /b 1
)

echo [OOBE Bypass] Configuring auto-logon...
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v "AutoAdminLogon" /t REG_SZ /d "1" /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v "DefaultUserName" /t REG_SZ /d "Admin" /f >nul 2>&1
'@
    if ($oobePassword) {
        $setupComplete += @"
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v "DefaultPassword" /t REG_SZ /d "$oobePassword" /f >nul 2>&1
"@
    } else {
        $setupComplete += @"
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v "DefaultPassword" /t REG_SZ /d "" /f >nul 2>&1
"@
    }
    $setupComplete += @'
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v "AutoLogonCount" /t REG_DWORD /d 1 /f >nul 2>&1

echo [OOBE Bypass] Force-skipping OOBE wizard...
reg add "HKLM\SYSTEM\Setup" /v "OOBEInProgress" /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\SYSTEM\Setup" /v "SetupType" /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\SYSTEM\Setup" /v "SetupPhase" /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\SYSTEM\Setup" /v "CmdLine" /t REG_SZ /d "" /f >nul 2>&1
reg add "HKLM\SYSTEM\Setup" /v "SystemSetupInProgress" /t REG_DWORD /d 0 /f >nul 2>&1

echo [OOBE Bypass] Disabling OOBE-related registry triggers...
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\OOBE" /v "UnattendCreatedUser" /t REG_DWORD /d 1 /f >nul 2>&1

echo [OOBE Bypass] Nuking OOBE scheduled tasks...
schtasks /change /tn "\Microsoft\Windows\Setup\OOBE\Shutdown" /disable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\Setup\OOBE\Logon" /disable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\Setup\OOBE\PostOOBE" /disable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\Setup\OOBE\Finalize" /disable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\Setup\OOBE\Setup" /disable >nul 2>&1

echo [OOBE Bypass] Complete. System will boot directly to desktop as Admin.
'@
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText((Join-Path $setupScriptsDir "SetupComplete.cmd"), $setupComplete, $utf8NoBom)

    # Also pre-set registry keys in the offline image hives so they're baked in
    Write-Host "  - Bypass keys pre-seeded in offline registry..." -ForegroundColor DarkGray
    # OOBE bypass keys in SOFTWARE hive
    # SOFTWARE hive OOBE bypass keys (safe to pre-seed -- Setup does not read these during apply)
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Setup\OOBE" /v "UnattendCreatedUser" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisableVOICE" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # NOTE: SetupType, SetupPhase, SystemSetupInProgress, OOBEInProgress are intentionally NOT
    # pre-seeded in the SYSTEM hive here. Windows Setup (running from boot.wim/WinPE) sets these
    # itself during the apply pass. Pre-seeding them to 0 can cause Setup to skip its guimode/
    # specialize configuration pass, resulting in a broken first boot. SetupComplete.cmd (which
    # runs AFTER Setup completes) handles the final OOBE state values at the correct time.

    Write-Host ("[OK] OOBE bypass injected - install will go straight to desktop as Admin") -ForegroundColor Green
    Write-Log -msg "OOBE Bypass: SetupComplete.cmd injected + offline reg keys pre-seeded"
} else {
    Write-Log -msg "OOBE Bypass skipped"
}
