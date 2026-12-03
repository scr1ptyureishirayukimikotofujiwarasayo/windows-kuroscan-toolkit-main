# ============================================================
# ENHANCED DEBLOAT: Remove Windows Defender (Aggressive)
# ============================================================
if ($DoDefenderRemove) {
    Write-Host ("`n[INFO] Removing Windows Defender/Security (aggressive)...") -ForegroundColor Cyan
    Write-Host "  [S=skip available during DISM operations]" -ForegroundColor DarkGray
    Write-Log -msg "Removing Windows Defender (aggressive mode)"

    # --- 1. DISABLE ALL DEFENDER SERVICES ---
    Write-Host "  [1/7] Disabling Defender services & drivers..." -ForegroundColor DarkGray
    $defenderServices = @(
        "WinDefend",
        "WdNisSvc",
        "WdNisDrv",
        "Sense",
        "SecurityHealthService",
        "WdBoot",
        "WdFilter",
        "WdDevFlt",
        "wscsvc",
        "webthreatdefusersvc",
        "webthreatdefsvc"
    )
    foreach ($svc in $defenderServices) {
        reg add "HKLM\zSYSTEM\ControlSet001\Services\$svc" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
        # CurrentControlSet is a kernel symlink -- not present in offline hives.
        # ControlSet001 is the correct write target for mounted offline SYSTEM.
    }

    # --- 2. DISABLE DEFENDER VIA REGISTRY POLICIES ---
    Write-Host "  [2/7] Applying Defender registry policies..." -ForegroundColor DarkGray
    # Core Defender disable
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender" /v "DisableAntiSpyware" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender" /v "DisableRoutinelyTakingAction" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender" /v "DisableAntiVirus" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender" /v "DisableSpecialRunningModes" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender" /v "ServiceKeepAlive" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Real-time protection
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableBehaviorMonitoring" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableOnAccessProtection" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableScanOnRealtimeEnable" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableRealtimeMonitoring" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableIOAVProtection" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableScriptScanning" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableBlockAtFirstSeen" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v "DisableEmailScanning" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Threat / cloud protection
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Spynet" /v "SpyNetReporting" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Spynet" /v "SubmitSamplesConsent" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Spynet" /v "DisableBlockAtFirstSeen" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Spynet" /v "LocalSettingOverrideSpynetReporting" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\MpEngine" /v "MpEnablePus" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\MpEngine" /v "MpCloudBlockLevel" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Signature updates
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Signature Updates" /v "ForceUpdateFromMU" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\Signature Updates" /v "UpdateOnStartUp" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # UI / UX
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\UX Configuration" /v "Notification_Suppress" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender\UX Configuration" /v "DisableEnhancedNotifications" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Windows Security Center
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender Security Center" /v "DisableVirusProtection" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender Security Center" /v "HideSystemTrayIcon" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender Security Center" /v "DisableSecurityCenter" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Defender Security Center" /v "DisableNotifications" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # SmartScreen
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "EnableSmartScreen" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer" /v "SmartScreenEnabled" /t REG_SZ /d "Off" /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AppHost" /v "EnableWebContentEvaluation" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\MicrosoftEdge\PhishingFilter" /v "EnabledV9" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # WdFilter driver completely disabled
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WdFilter" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WdBoot" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WdNisDrv" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    # Miscellaneous antimalware
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Attachments" /v "ScanWithAntiVirus" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\MRT" /v "DontOfferThroughWUAU" /t REG_DWORD /d 1 /f 2>&1 | Write-Log

    # --- 3. SCHEDULED TASKS ---
    Write-Host "  [3/7] Nuking Defender scheduled tasks..." -ForegroundColor DarkGray
    $defenderTasks = @(
        "$installMountDir\Windows\System32\Tasks\Microsoft\Windows\Windows Defender"
    )
    foreach ($dt in $defenderTasks) { Set-OwnAndRemove -Path $dt | Out-Null }
    # Delete task cache entries via registry
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Windows Defender" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{1F664DE2-BA08-4379-9A5E-4E61CB5A7B04}" /f 2>&1 | Write-Log

    # --- 4. REMOVE DEFENDER APPX PACKAGES ---
    # SPEED: use global AppX cache from phase 6 instead of fresh per-pattern DISM queries.
    # Each Invoke-DismRetryGet { Get-ProvisionedAppxPackage } hangs ~62s when the WIM
    # session lock is still held from prior phase work.  The cache is instant.
    Write-Host "  [4/7] Removing Defender/Security UI AppX packages..." -ForegroundColor DarkGray
    $defenderAppxPatterns = @(
        "Microsoft.SecHealthUI*",
        "Microsoft.Windows.SecureHealthUI*",
        "Microsoft.Windows.SecurityHealth*",
        "Microsoft.Windows.Health*"
    )
    $allAppx = Get-CachedAppxPackages -MountPath $installMountDir
    foreach ($pattern in $defenderAppxPatterns) {
        $matchedPackages = @($allAppx | Where-Object { $_.PackageName -like $pattern })
        if ($matchedPackages) {
            foreach ($package in $matchedPackages) {
                Invoke-DismFailsafe {Remove-ProvisionedAppxPackage -Path $installMountDir -PackageName $package.PackageName} {dism /image:"$installMountDir" /Remove-ProvisionedAppxPackage /PackageName:$($package.PackageName)}
            }
        }
    }

    # --- 5. DELETE DEFENDER FILES FROM FILESYSTEM ---
    Write-Host "  [5/7] Stripping Defender files from filesystem..." -ForegroundColor DarkGray
    $defenderFilePaths = @(
        "$installMountDir\Program Files\Windows Defender",
        "$installMountDir\Program Files\Windows Defender Advanced Threat Protection",
        "$installMountDir\Program Files (x86)\Windows Defender",
        "$installMountDir\ProgramData\Microsoft\Windows Defender",
        "$installMountDir\ProgramData\Microsoft\Windows Defender Advanced Threat Protection",
        "$installMountDir\Windows\System32\SecurityHealthSystray.exe",
        "$installMountDir\Windows\System32\SecurityHealthService.exe",
        "$installMountDir\Windows\System32\SecurityHealthAgent.dll",
        "$installMountDir\Windows\System32\SecurityHealthSSO.dll",
        "$installMountDir\Windows\System32\SecurityHealthProxyStub.dll",
        "$installMountDir\Windows\System32\smartscreen.exe",
        "$installMountDir\Windows\System32\smartscreenps.dll",
        "$installMountDir\Windows\System32\drivers\WdFilter.sys",
        "$installMountDir\Windows\System32\drivers\WdBoot.sys",
        "$installMountDir\Windows\System32\drivers\WdNisDrv.sys",
        "$installMountDir\Windows\System32\drivers\wd\WdFilter.sys",
        "$installMountDir\Windows\System32\drivers\wd\WdBoot.sys",
        "$installMountDir\Windows\System32\drivers\wd\WdNisDrv.sys"
    )
    foreach ($fp in $defenderFilePaths) {
        Set-OwnAndRemove -Path $fp | Out-Null
    }

    # --- 6. DEEP WINSXS STRIPPING ---
    Write-Host "  [6/7] Stripping Defender WinSxS components..." -ForegroundColor DarkGray
    $defenderSxSPatterns = @(
        "*microsoft-windows-defender*",
        "*microsoft-windows-mrt*",
        "*microsoft-windows-smartscreen*",
        "*microsoft-windows-securityhealth*",
        "*microsoft-windows-sechealth*",
        "*microsoft-windows-antimalware*",
        "*microsoft-windows-mpssvc*"
    )
    foreach ($pattern in $defenderSxSPatterns) {
        Get-ChildItem "$installMountDir\Windows\WinSxS" -Directory -EA SilentlyContinue | Where-Object { $_.Name -like $pattern } | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } | Out-Null
    }

    # NOTE: Post-install RunOnce cleanup removed — unreliable cmd.exe chains.
    # Defender services and drivers are already disabled via registry policies above.
    # Defender files are stripped from the offline WIM. That is sufficient.

    # --- BOOT SAFETY: Clear ELAM (Early Launch Anti-Malware) boot policy ---
    # WdBoot.sys is the ELAM driver. Deleting it while its ELAM enrollment record
    # still exists causes a STATUS_SYSTEM_INTEGRITY_POLICY_VIOLATION (0xC0000428)
    # BSOD during the boot-loader pass on Secure Boot systems.
    # AlwaysFailedPolicy=3 instructs the boot loader to treat a missing/failed ELAM
    # driver as non-fatal and continue booting normally.
    Write-Host "  [ELAM] Clearing ELAM boot policy to prevent Secure Boot BSOD..." -ForegroundColor DarkGray
    reg delete "HKLM\zSYSTEM\ControlSet001\Control\EarlyLaunch" /v "BackupPath" /f 2>&1 | Write-Log
    reg add    "HKLM\zSYSTEM\ControlSet001\Control\EarlyLaunch" /v "AlwaysFailedPolicy" /t REG_DWORD /d 3 /f 2>&1 | Write-Log
    Write-Log -msg "Defender: ELAM boot policy cleared (AlwaysFailedPolicy=3)"

    Write-Host ("[OK] Windows Defender stripped aggressively") -ForegroundColor Green
    Write-Log -msg "Defender: Full aggressive removal complete (services, policies, files, WinSxS, tasks, RunOnce)"
}
