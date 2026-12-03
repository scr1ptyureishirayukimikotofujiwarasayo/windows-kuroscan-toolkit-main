# # Remove Recall (Have conflict with Explorer)
# Write-Host "`nRemoving Recall..."
# Write-Log -msg "Removing Recall"
# dism /image:$installMountDir /Disable-Feature /FeatureName:'Recall' /Remove 2>&1 | Write-Log
# Write-Host "Done"

# # Remove OutlookPWA
# Write-Host "`nRemoving Outlook..." -ForegroundColor Cyan
# Write-Log -msg "Removing OutlookPWA"
# Get-ChildItem "$installMountDir\Windows\WinSxS\amd64_microsoft-windows-outlookpwa*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
# Write-Host "Done" -ForegroundColor Green

# Remove OneDrive
if ($DoOnedriveRemove) {
    Write-Host ("`n[INFO] Removing OneDrive...") -ForegroundColor Cyan
    Write-Log -msg "Defining OneDrive Setup file paths"
    # $oneDriveSetupPath1 = Join-Path -Path $installMountDir -ChildPath 'Windows\System32\OneDriveSetup.exe'
    $oneDriveSetupPath2 = Join-Path -Path $installMountDir -ChildPath 'Windows\SysWOW64\OneDriveSetup.exe'
    # $oneDriveSetupPath3 = (Join-Path -Path $installMountDir -ChildPath 'Windows\WinSxS\*microsoft-windows-onedrive-setup*\OneDriveSetup.exe' | Get-Item -ErrorAction SilentlyContinue).FullName
    # $oneDriveSetupPath4 = (Get-ChildItem "$installMountDir\Windows\WinSxS\amd64_microsoft-windows-onedrive-setup*" -Directory).FullName
    $oneDriveShortcut = Join-Path -Path $installMountDir -ChildPath 'Users\Default\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\OneDrive.lnk'

    Write-Log -msg "Removing OneDrive"
    Set-OwnAndRemove -Path $oneDriveSetupPath2 | Out-Null
    Set-OwnAndRemove -Path $oneDriveShortcut | Out-Null
    # Enhanced: Remove OneDrive WinSxS components
    Get-ChildItem "$installMountDir\Windows\WinSxS\*onedrive*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\Windows\WinSxS\*skydrive*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    # Remove OneDrive from System32/SysWOW64
    Set-OwnAndRemove -Path "$installMountDir\Windows\System32\OneDriveSetup.exe" | Out-Null
    Set-OwnAndRemove -Path "$installMountDir\Windows\System32\OneDrive.ico" | Out-Null
    # Remove OneDrive appdata folder
    Set-OwnAndRemove -Path "$installMountDir\Users\Default\OneDrive" | Out-Null
    Set-OwnAndRemove -Path "$installMountDir\Users\Default\AppData\Local\Microsoft\OneDrive" | Out-Null

    Write-Host ("[OK] OneDrive Removed") -ForegroundColor Green
    Write-Log -msg "OneDrive removed successfully"
} else {
    Write-Log -msg "OneDrive removal skipped"
}

# Remove EDGE
if ($DoEDGERemove) {
    Write-Host ("`n[INFO] Removing EDGE...") -ForegroundColor Cyan
    Write-Host "  [S=skip during DISM operations]" -ForegroundColor DarkGray
    Write-Log -msg "Removing EDGE"

    # Remove Edge using DISM
    Write-Host "  [1/6] Executing DISM - Remove-Edge..." -ForegroundColor DarkGray
    Write-Log -msg "Executing DISM - Remove-Edge"
    dism /image:"$installMountDir" /Remove-Edge 2>&1 | Write-Log

    # Edge Patterns
    Write-Host "  [2/6] Removing Edge provisioned packages..." -ForegroundColor DarkGray
    $EDGEpatterns = @(
        "Microsoft.MicrosoftEdge.Stable*",
        "Microsoft.MicrosoftEdgeDevToolsClient*",
        # "Microsoft.Win32WebViewHost*",   # CRITICAL: WebView2 runtime - breaks Store, Office, Teams
        "MicrosoftWindows.Client.WebExperience*"        # Removing Breaks Widgets
    )

    # Remove Edge Packages
    # Use the global AppX cache (populated in phase 03) to avoid 60-second DISM lock-wait
    # hangs caused by fresh Get-ProvisionedAppxPackage calls after heavy phase-03 work.
    $edgeAppxCache = Get-CachedAppxPackages -MountPath $installMountDir
    foreach ($pattern in $EDGEpatterns) {
        $matchedPackages = @($edgeAppxCache | Where-Object { $_.PackageName -like $pattern })
        if ($matchedPackages) {
            foreach ($package in $matchedPackages) {
                $removalResult = Invoke-DismFailsafe {Remove-ProvisionedAppxPackage -Path $installMountDir -PackageName $package.PackageName} {dism /image:$installMountDir /Remove-ProvisionedAppxPackage /PackageName:$($package.PackageName)}
                if (-not $removalResult) {
                    Write-ErrorLog -Message "Failed to remove Edge package: $($package.PackageName)" -Level "WARN" -Source "EdgeRemoval"
                }
            }
        }
    }

     # Remove WebView2 if not already removed (PROTECTED FOR ALL VERSIONS - breaks Office 365, Teams, VS Code, Discord)
    # CRITICAL: WebView2 is used by 100+ applications including Office 365, Teams, VS Code, Discord, Slack, etc.
    # Removing WebView2 will cause these apps to fail to launch with no error message.
    # This is protected for ALL Windows versions (not just Win11) to prevent post-install app failures.
    if ($buildNumber -lt 22000) {
        Write-Host "  [3.5/6] Skipping WebView2 removal (required by Office 365, Teams, VS Code, Discord, 100+ apps)..." -ForegroundColor DarkGray
        Write-Log -msg "PROTECTED: WebView2 NOT removed - required for Office 365, Teams, and 100+ modern applications"
        # Original harmful code removed:
        # Get-WindowsCapability -Path $installMountDir | Where-Object { $_.Name -like "Edge.Webview2.Platform*" } | ForEach-Object { Remove-WindowsCapability... }
    } else {
        Write-Log -msg "Skipped WebView2 capability removal: required for Win11 OOBE and modern applications"
    }

    # Modifying reg keys
    Write-Host "  [3/6] Tweaking registry..." -ForegroundColor DarkGray
    Write-Log -msg "Registry tweaks for EDGE"
    try {
        reg unload HKLM\zSOFTWARE 2>$null; reg unload HKLM\zSYSTEM 2>$null; reg unload HKLM\zNTUSER 2>$null; reg unload HKLM\zDEFAULT 2>$null
        reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
        reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log
        reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
        reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log

        # Registry operations
        reg delete "HKLM\zSOFTWARE\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zDEFAULT\Software\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zNTUSER\Software\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\Microsoft\Active Setup\Installed Components\{9459C573-B17A-45AE-9F64-1857B5D58CEE}" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\ControlSet001\Services\edgeupdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\ControlSet001\Services\edgeupdatem" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge Update" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Policies\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Policies\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\EdgeUpdate" /v "UpdateDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log

        # Disable Edge updates and installation
        $registryKeys = @(
            "HKLM\zSOFTWARE\Microsoft\EdgeUpdate",
            "HKLM\zSOFTWARE\Policies\Microsoft\EdgeUpdate",
            "HKLM\zSOFTWARE\WOW6432Node\Microsoft\EdgeUpdate",
            "HKLM\zNTUSER\Software\Microsoft\EdgeUpdate",
            "HKLM\zNTUSER\Software\Policies\Microsoft\EdgeUpdate"
        )
        foreach ($key in $registryKeys) {
            reg add "$key" /v "DoNotUpdateToEdgeWithChromium" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "$key" /v "UpdaterExperimentationAndConfigurationServiceControl" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "$key" /v "InstallDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        }
    }
    catch {
        Write-Log -msg "Error modifying registry: $_"
    }
    finally {
        # Always unload registry hives regardless of errors
        reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
        reg unload HKLM\zSYSTEM 2>&1 | Write-Log
        reg unload HKLM\zNTUSER 2>&1 | Write-Log
        reg unload HKLM\zDEFAULT 2>&1 | Write-Log
    }

    # Remove EDGE files
    Write-Host "  [4/6] Cleaning up shortcuts and Edge files..." -ForegroundColor DarkGray
    Write-Log -msg "Removing EDGE related files"
    Remove-Item -Path "$installMountDir\Program Files\Microsoft\Edge" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\Program Files\Microsoft\EdgeCore" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\Program Files\Microsoft\EdgeUpdate" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\Program Files (x86)\Microsoft\Edge" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\Program Files (x86)\Microsoft\EdgeCore" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\Program Files (x86)\Microsoft\EdgeUpdate" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$installMountDir\ProgramData\Microsoft\EdgeUpdate" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log

    # Win11 OOBE depends on WebView2 - only delete EdgeWebView files on Win10
    if ($buildNumber -lt 22000) {
        Remove-Item -Path "$installMountDir\Program Files\Microsoft\EdgeWebView" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
        Remove-Item -Path "$installMountDir\Program Files (x86)\Microsoft\EdgeWebView" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
        Set-OwnAndRemove -Path (Join-Path -Path $installMountDir -ChildPath 'Windows\System32\Microsoft-Edge-WebView') | Out-Null
    } else {
        Write-Log -msg "Skipped EdgeWebView file deletion: required for Win11 OOBE"
    }
    Get-ChildItem "$installMountDir\ProgramData\Microsoft\Windows\AppRepository\Packages\Microsoft.MicrosoftEdge.Stable*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\ProgramData\Microsoft\Windows\AppRepository\Packages\Microsoft.MicrosoftEdgeDevToolsClient*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    # Edge WinSxS cleanup is handled by the main conservative WinSxS pass
    # Remove Edge temp and cache dirs (safe file-level cleanup only)
    Set-OwnAndRemove -Path "$installMountDir\ProgramData\Microsoft\Edge" | Out-Null
    Set-OwnAndRemove -Path "$installMountDir\Users\Default\AppData\Local\Microsoft\Edge" | Out-Null
    # EdgeWebView System32 path handled in the Win10-only guard above

    # Removing EDGE-Task
    Write-Host "  [5/6] Cleaning up Edge scheduled tasks..." -ForegroundColor DarkGray
    Get-ChildItem -Path "$installMountDir\Windows\System32\Tasks\MicrosoftEdge*" -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log

    # For Windows 10 (Legacy EDGE)
    if ($buildNumber -lt 22000) {
        Get-ChildItem -Path "$installMountDir\Windows\SystemApps\Microsoft.MicrosoftEdge*" -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    }

    Write-Host "  [6/6] Edge removal complete" -ForegroundColor DarkGray
    Write-Log -msg "Microsoft Edge removal completed"
} else {
    Write-Log -msg "Edge removal cancelled"
}
