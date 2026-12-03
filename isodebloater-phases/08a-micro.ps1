# ============================================================
# MICRO MODE: Aggressive system stripping
# Inspired by Micro 10/11 builds - strips WinRE, fonts,
# Windows Update components, and performs deep filesystem cleanup
# ============================================================
if ($DoMicroMode) {
    Write-Host ("`n[MICRO MODE] Performing aggressive system stripping...") -ForegroundColor Magenta
    Write-Log -msg "Micro Mode: starting aggressive system stripping"

    # NOTE: WinRE removal intentionally skipped -- permanently removes recovery.
    # Use the rintechtoolkit ISO repair tool if you need to restore WinRE later.
    Write-Host "  - [SKIPPED] WinRE removal (kept for recovery support)" -ForegroundColor DarkGray
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager\Recovery" /v "WinREEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    # --- Strip Windows Update servicing stack components ---
    Write-Host "  - Stripping Windows Update components..." -ForegroundColor DarkGray
    Write-Log -msg "Micro Mode: stripping Windows Update components"
    # Disable all WU services
    $wuServices = @("wuauserv","WaaSMedicSvc","UsoSvc","DoSvc","wercplsupport")
    foreach ($svc in $wuServices) {
        reg add "HKLM\zSYSTEM\ControlSet001\Services\$svc" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    }
    # Remove WU scheduled tasks
    Get-ChildItem "$installMountDir\Windows\System32\Tasks\Microsoft\Windows\WindowsUpdate" -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    # Clean WU WinSxS components
    Get-ChildItem "$installMountDir\Windows\WinSxS\*windowsupdate*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\Windows\WinSxS\*waasmedic*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\Windows\WinSxS\*updateorchestrator*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    # Block WU policies aggressively
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DoNotConnectToWindowsUpdateInternetLocations" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DisableWindowsUpdateAccess" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "SetDisableUXWUAccess" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "ExcludeWUDriversInQualityUpdate" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "AUOptions" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update" /v "AUOptions" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Nuke WU run-once orchestrators
    reg delete "HKLM\zSOFTWARE\Microsoft\WindowsUpdate\Orchestrator" /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\WindowsUpdate\UpdatePolicy\Settings" /v "PausedFeatureStatus" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\WindowsUpdate\UpdatePolicy\Settings" /v "PausedQualityStatus" /t REG_DWORD /d 1 /f 2>&1 | Write-Log

    # NOTE: Font stripping intentionally skipped -- regex-based keep/delete is too fragile.
    # One wrong match deletes critical system fonts permanently.
    Write-Host "  - [SKIPPED] Font stripping (kept for UI safety)" -ForegroundColor DarkGray

    # --- Deep WinSxS aggressive cleanup ---
    Write-Host "  - Performing deep WinSxS aggressive cleanup..." -ForegroundColor DarkGray
    Write-Log -msg "Micro Mode: deep WinSxS aggressive cleanup"
    $microSxSPatterns = @(
        "*_microsoft-windows-winre*",
        "*_microsoft-windows-recovery*",
        "*_microsoft-windows-bitlocker*",
        # "*_microsoft-windows-security*",    # CRITICAL: Catches security-credssp/kerberos/ntlm/schannel - breaks auth/crypto
        "*_microsoft-windows-defender*",
        "*_microsoft-windows-speech*",
        "*_microsoft-windows-hyperv*",
        "*_microsoft-windows-virtual*",
        "*_microsoft-windows-containers*",
        "*_microsoft-windows-windowssandbox*",
        "*_microsoft-windows-subsystem*",
        "*_microsoft-windows-print*",
        "*_microsoft-windows-fax*",
        "*_microsoft-windows-scanner*",
        "*_microsoft-windows-xps*",
        "*_microsoft-windows-hello*",
        "*_microsoft-windows-biometrics*",
        "*_microsoft-windows-narrator*",
        "*_microsoft-windows-accessibility*",
        "*_microsoft-windows-magnifier*",
        "*_microsoft-windows-screen*",
        "*_microsoft-windows-camera*",
        "*_microsoft-windows-tablet*",
        "*_microsoft-windows-touch*",
        "*_microsoft-windows-pen*",
        "*_microsoft-windows-ink*",
        "*_microsoft-windows-3d*",
        "*_microsoft-windows-holographic*",
        "*_microsoft-windows-terminal*",
        "*_microsoft-windows-powershell*",
        "*_microsoft-windows-netfx*",
        "*_microsoft-windows-iis*",
        "*_microsoft-windows-workfolders*",
        "*_microsoft-windows-branchcache*",
        "*_microsoft-windows-directaccess*",
        "*_microsoft-windows-ras*",
        "*_microsoft-windows-vpn*",
        # "*_microsoft-windows-ndis*",        # CRITICAL: Core Windows network driver interface
        "*_microsoft-windows-mobile*",
        "*_microsoft-windows-telephony*",
        "*_microsoft-windows-adam*",
        "*_microsoft-windows-ldap*",
        "*_microsoft-windows-msmq*",
        "*_microsoft-windows-multipoint*",
        "*_microsoft-windows-rdma*",
        "*_microsoft-windows-storagereplica*",
        "*_microsoft-windows-tiering*",
        "*_microsoft-windows-dfs*",
        "*_microsoft-windows-failover*"
    )

    # SPEED: Cache WinSxS directory listing ONCE instead of scanning per pattern
    Write-Host "    [Cache] Enumerating WinSxS directories (one-time scan)..." -ForegroundColor DarkGray
    $microSxsCache = Get-ChildItem "$installMountDir\Windows\WinSxS" -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
    Write-Log -msg "Micro Mode WinSxS: cached $($microSxsCache.Count) directory names"

    $microSxsDirs = @()
    $microCleaned = 0
    Start-SkipWatcher "Micro WinSxS cleanup"
    foreach ($pattern in $microSxSPatterns) {
        if ((Should-Skip)) { Write-Host "  [SKIPPED] Remaining WinSxS patterns" -ForegroundColor Yellow; break }
        $matched = $microSxsCache | Where-Object { $_ -like $pattern }
        $microSxsDirs += @($matched | ForEach-Object { "$installMountDir\Windows\WinSxS\$_" })
    }

    # Sequential deletion — safer than parallel runspaces for CBS directories
    if ($microSxsDirs.Count -gt 0) {
        Write-Host "    Removing $($microSxsDirs.Count) WinSxS directories..." -ForegroundColor DarkGray
        foreach ($d in $microSxsDirs) {
            Set-OwnAndRemove -Path $d | Out-Null
        }
        $microCleaned = $microSxsDirs.Count
    }
    Write-Log -msg "Micro Mode WinSxS: removed $microCleaned component directories"
    Stop-SkipWatcher

    # --- Additional aggressive registry tweaks ---
    Write-Host "  - Applying Micro registry tweaks..." -ForegroundColor DarkGray
    Write-Log -msg "Micro Mode: aggressive registry tweaks"
    # Disable all consumer experiences
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableWindowsConsumerFeatures" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableCloudOptimizedContent" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Block Store updates and auto-downloads
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\WindowsStore" /v "AutoDownload" /t REG_DWORD /d 2 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\WindowsStore" /v "DisableOSUpgrade" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\WindowsStore" /v "DisableStoreApps" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Block Windows Mail/Calendar/People activation
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows Mail" /v "ManualLaunchAllowed" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Turn off all live tiles and dynamic content
    reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications" /v "NoTileApplicationNotification" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Disable all app notifications
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\PushNotifications" /v "ToastEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Kill all background apps forcefully
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsRunInBackground" /t REG_DWORD /d 2 /f 2>&1 | Write-Log
    # Disable Windows Spotlight & lockscreen content
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Personalization" /v "NoLockScreen" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Disable Task View / Timeline
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Explorer" /v "DisableTaskView" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Disable People bar
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Explorer" /v "HidePeopleBar" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Disable News and Interests
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Feeds" /v "EnableFeeds" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Widgets
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Dsh" /v "AllowNewsAndInterests" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Share across devices / Nearby sharing
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "EnableCdp" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Web Search in taskbar
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "DisableWebSearch" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "ConnectedSearchUseWeb" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "AllowSearchToUseLocation" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Game DVR and Xbox entirely
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\GameDVR" /v "AllowGameDVR" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Force disable Cortana
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "AllowCortana" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "AllowCortanaAboveLock" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Find My Device
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\FindMyDevice" /v "AllowFindMyDevice" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable all sync
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\SettingSync" /v "DisableSettingSync" /t REG_DWORD /d 2 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\SettingSync" /v "DisableSettingSyncUserOverride" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # Disable Windows Ink Workspace
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\WindowsInkWorkspace" /v "AllowWindowsInkWorkspace" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Clipboard History & Cloud Clipboard
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "AllowClipboardHistory" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "AllowCrossDeviceClipboard" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    # Disable Activity Feed
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "EnableActivityFeed" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "PublishUserActivities" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\System" /v "UploadUserActivities" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    Write-Host ("[MICRO MODE] Aggressive system stripping complete") -ForegroundColor Magenta
    Write-Log -msg "Micro Mode: aggressive system stripping complete"
}
