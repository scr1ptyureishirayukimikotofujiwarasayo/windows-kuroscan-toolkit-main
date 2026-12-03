# ============================================================
# ENHANCED DEBLOAT: Service Disabling
# ============================================================
if ($DoServicesDisable) {
    Write-Host ("`n[INFO] Disabling unnecessary services...") -ForegroundColor Cyan
    Write-Log -msg "Disabling unnecessary services"
    Write-Host "  Press [S] to skip remaining services" -ForegroundColor DarkGray
    Start-SkipWatcher "Service disabling"

    $servicesToDisable = @(
        @{Name="DiagTrack"; Start=4},
        @{Name="dmwappushsvc"; Start=4},
        @{Name="diagnosticshub.standardcollector.service"; Start=4},
        @{Name="WpcMonSvc"; Start=4},
        @{Name="WMPNetworkSvc"; Start=4},
        # wlidsvc, UnistoreSvc, UserDataSvc, OneSyncSvc form the MS Account/sync chain.
        # Disabling all blocks Win11 Home OOBE. Moved to extreme-only.
        @{Name="WSearch"; Start=4},         # NOTE: Disables Start Menu/file/Outlook search entirely
        @{Name="SysMain"; Start=4},         # NOTE: Disabling on HDDs significantly slows boot & app launch
        @{Name="MapsBroker"; Start=4},
        @{Name="lfsvc"; Start=4},
        @{Name="PhoneSvc"; Start=4},
        @{Name="MessagingService"; Start=4},
        @{Name="PimIndexMaintenanceSvc"; Start=4},
        @{Name="BcastDVRUserService"; Start=4},
        @{Name="XblAuthManager"; Start=4},
        @{Name="XblGameSave"; Start=4},
        @{Name="XboxNetApiSvc"; Start=4},
        @{Name="XboxGipSvc"; Start=4},
        @{Name="WalletService"; Start=4},
        @{Name="PrintNotify"; Start=4},
        @{Name="LicenseManager"; Start=4},   # NOTE: May break Store app license validation
        @{Name="WbioSrvc"; Start=4},
        @{Name="FrameServer"; Start=4},
        @{Name="CaptureService"; Start=4},
        @{Name="SensorService"; Start=4},
        @{Name="SensorDataService"; Start=4},
        @{Name="SensrSvc"; Start=4},
        @{Name="TabletInputService"; Start=4},
        @{Name="TrkWks"; Start=4},
        @{Name="FontCache"; Start=4},        # NOTE: Slows first boot & font rendering; cache rebuilds on live system
        @{Name="DusmSvc"; Start=4},
        @{Name="WpnService"; Start=4},       # NOTE: Disables all push notifications system-wide
        @{Name="StiSvc"; Start=4},
        @{Name="wisvc"; Start=4},
        @{Name="RetailDemo"; Start=4},
        @{Name="tzautoupdate"; Start=4},
        @{Name="W32Time"; Start=3},
        @{Name="wcncsvc"; Start=4},
        @{Name="WerSvc"; Start=3},
        @{Name="WiaRpc"; Start=4}
    )

    # Extreme debloat: disable even more services
    # WARNING: Spooler=printing breaks, LanmanServer=no file sharing, hidserv=breaks special keyboards/mice
    if ($DoExtremeDebloat) {
        $servicesToDisable += @(
            # MS Account/sync chain - blocks Win11 Home OOBE
            @{Name="wlidsvc"; Start=4},          # WARNING: Blocks MS Account sign-in during OOBE
            @{Name="UnistoreSvc"; Start=4},      # WARNING: Breaks account sync chain
            @{Name="UserDataSvc"; Start=4},      # WARNING: Breaks account sync chain
            @{Name="OneSyncSvc"; Start=4},       # WARNING: Breaks account sync chain
            @{Name="Spooler"; Start=4},          # WARNING: Breaks all printing
            @{Name="LanmanServer"; Start=4},     # WARNING: Breaks file/printer sharing
            @{Name="LanmanWorkstation"; Start=3},
            @{Name="fdPHost"; Start=4},
            @{Name="FDResPub"; Start=4},
            @{Name="SSDPSRV"; Start=4},
            @{Name="upnphost"; Start=4},
            @{Name="SCardSvr"; Start=4},
            @{Name="ScDeviceEnum"; Start=4},
            @{Name="SmsRouter"; Start=4},
            @{Name="BTAGService"; Start=4},      # WARNING: Breaks Bluetooth audio
            @{Name="bthserv"; Start=4},          # WARNING: Breaks all Bluetooth
            @{Name="Fax"; Start=4},
            @{Name="hidserv"; Start=4}           # WARNING: Breaks enhanced keyboards/mice/media keys
        )
    }

    $svcTotal = $servicesToDisable.Count

    # SPEED: batch all service Start values into one .reg import instead of
    # spawning a separate reg.exe process for each service (~57+ processes saved)
    $regLines = @('Windows Registry Editor Version 5.00')
    $skipped  = 0
    foreach ($svc in $servicesToDisable) {
        if ((Should-Skip)) {
            $skipped = $servicesToDisable.Count - ($servicesToDisable.IndexOf($svc))
            Write-Host "  [SKIPPED] Remaining $skipped services" -ForegroundColor Yellow
            Write-Log -msg "SKIPPED: $skipped services (user requested)"
            Write-ErrorLog -Message "Service disabling: $skipped services skipped by user" -Level "SKIP" -Source "Services"
            break
        }
        $regLines += ''
        $regLines += "[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\$($svc.Name)]"
        $regLines += "`"Start`"=dword:$('{0:D8}' -f [int]$svc.Start)"
    }
    Write-Progress -Activity "Disabling Services" -Status "Writing $svcTotal service entries..." -PercentComplete 50
    $svcRegFile = "$env:TEMP\wid_svc_$([Guid]::NewGuid().ToString('N').Substring(0,8)).reg"
    ($regLines -join "`r`n") | Out-File -FilePath $svcRegFile -Encoding Unicode -NoNewline
    reg import $svcRegFile 2>&1 | Write-Log
    Remove-Item $svcRegFile -Force -ErrorAction SilentlyContinue
    Write-Progress -Activity "Disabling Services" -Completed
    Write-Log -msg "Disabled $($svcTotal - $skipped) unnecessary services"
    Stop-SkipWatcher

    Write-Host ("[OK] Services disabled") -ForegroundColor Green
}

# ============================================================
# ENHANCED DEBLOAT: Performance Tweaks
# ============================================================
if ($DoPerformanceTweaks) {
    Write-Host ("`n[INFO] Applying performance tweaks...") -ForegroundColor Cyan
    Write-Log -msg "Applying performance tweaks"

    # Disable visual effects for performance
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" /v "VisualFXSetting" /t REG_DWORD /d 3 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Control Panel\Desktop\WindowMetrics" /v "MinAnimate" /t REG_SZ /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Control Panel\Desktop" /v "UserPreferencesMask" /t REG_BINARY /d 90,12,03,80,10,00,00,00 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Control Panel\Desktop" /v "MenuShowDelay" /t REG_SZ /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarAnimations" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    # CPU / Memory performance
    reg add "HKLM\zSYSTEM\ControlSet001\Control\PriorityControl" /v "Win32PrioritySeparation" /t REG_DWORD /d 38 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager\Memory Management" /v "LargeSystemCache" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager\Memory Management" /v "DisablePagingExecutive" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager\Memory Management\PrefetchParameters" /v "EnablePrefetcher" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager\Memory Management\PrefetchParameters" /v "EnableSuperfetch" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    # Disable hibernation
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Power" /v "HibernateEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Control\Power" /v "HibernateEnabledDefault" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    # Network optimizations
    reg add "HKLM\zSYSTEM\ControlSet001\Services\Tcpip\Parameters" /v "DisableTaskOffload" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v "NetworkThrottlingIndex" /t REG_DWORD /d 4294967295 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Psched" /v "NonBestEffortLimit" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\Tcpip\Parameters" /v "EnableICMPRedirect" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    # Disable Game Mode
    reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AllowAutoGameMode" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\GameDVR" /v "AppCaptureEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log

    Write-Host ("[OK] Performance tweaks applied") -ForegroundColor Green
    Write-Log -msg "Performance tweaks applied"
}

# ============================================================
# ENHANCED DEBLOAT: Disable Windows Update
# ============================================================
if ($DoWinUpdateDisable) {
    Write-Host ("`n[INFO] Disabling Windows Update...") -ForegroundColor Cyan
    Write-Log -msg "Disabling Windows Update"
    Write-Host "  [WARNING] Disabling WU before OOBE can block:" -ForegroundColor Yellow
    Write-Host "    - Dynamic driver fetching during Windows Setup" -ForegroundColor Yellow
    Write-Host "    - Cumulative update integration during OOBE" -ForegroundColor Yellow
    Write-Host "    - 'Checking for updates' may hang indefinitely" -ForegroundColor Yellow
    if ($DoOOBEBypass) {
        Write-Host "  [!] NOTE: WU disabled + OOBE bypass active - system will have NO auto-updates." -ForegroundColor Red
    }

    # Disable WU service
    reg add "HKLM\zSYSTEM\ControlSet001\Services\wuauserv" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WaaSMedicSvc" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\UsoSvc" /v "Start" /t REG_DWORD /d 3 /f 2>&1 | Write-Log

    # Disable automatic updates via policy
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "AUOptions" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "ExcludeWUDriversInQualityUpdate" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    # CAUTION: DoNotConnectToWindowsUpdateInternetLocations blocks dynamic driver fetching during Windows Setup
    # reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DoNotConnectToWindowsUpdateInternetLocations" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DisableWindowsUpdateAccess" /t REG_DWORD /d 1 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "SetDisableUXWUAccess" /t REG_DWORD /d 1 /f 2>&1 | Write-Log

    Write-Host ("[OK] Windows Update disabled") -ForegroundColor Green
}

# ============================================================
# ENHANCED DEBLOAT: Remove Widgets
# ============================================================
if ($DoWidgetsRemove) {
    Write-Host ("`n[INFO] Removing Widgets...") -ForegroundColor Cyan
    Write-Log -msg "Removing Widgets"

    # Remove Widgets AppX packages
    # SPEED: use global AppX cache from phase 6 instead of a fresh DISM query
    # (avoids ~60-second DISM lock-wait per pattern after heavy phase-6 work)
    Write-Host "  [1/4] Removing Widgets AppX packages..." -ForegroundColor DarkGray
    $widgetPatterns = @(
        "MicrosoftWindows.Client.WebExperience*",
        "Microsoft.WindowsWidgets*",
        "Microsoft.Widgets*"
    )
    $allAppx = Get-CachedAppxPackages -MountPath $installMountDir
    foreach ($pattern in $widgetPatterns) {
        $matchedPackages = @($allAppx | Where-Object { $_.PackageName -like $pattern })
        if ($matchedPackages) {
            foreach ($package in $matchedPackages) {
                Invoke-DismFailsafe {Remove-ProvisionedAppxPackage -Path $installMountDir -PackageName $package.PackageName} {dism /image:"$installMountDir" /Remove-ProvisionedAppxPackage /PackageName:$($package.PackageName)}
            }
        }
    }

    # Disable Widgets via policy
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Dsh" /v "AllowNewsAndInterests" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\PolicyManager\default\NewsAndInterests\AllowNewsAndInterests" /v "value" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Feeds" /v "ShellFeedsTaskbarViewMode" /t REG_DWORD /d 2 /f 2>&1 | Write-Log

    # Remove Widgets scheduled tasks
    Set-OwnAndRemove -Path "$installMountDir\Windows\System32\Tasks\Microsoft\Windows\Windows Feeds" | Out-Null

    # Remove Widgets files
    Get-ChildItem "$installMountDir\Program Files\WindowsApps\MicrosoftWindows.Client.WebExperience*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\Windows\WinSxS\*webexperience*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log

    # Disable Widgets services (moved here from ServicesDisable so they're always handled together)
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WidgetService" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\ControlSet001\Services\WSearchIdxPi" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
    Write-Log -msg "Disabled Widgets services"

    Write-Host ("[OK] Widgets removed") -ForegroundColor Green
}

# ============================================================
# ENHANCED DEBLOAT: Remove Hyper-V
# ============================================================
if ($DoHyperVRemove) {
    Write-Host ("`n[INFO] Removing Hyper-V components...") -ForegroundColor Cyan
    Write-Log -msg "Removing Hyper-V"

    # SPEED: wait for any background DISM to idle before issuing new DISM calls,
    # preventing the 62-second-per-call Error 32 hangs on the WIM session lock.
    Wait-ForDismIdle -MaxWaitSeconds 20

    # Disable Hyper-V features via PS cmdlet (primary) instead of DISM CLI.
    # The PS cmdlet handles lock contention internally and skips features that
    # are absent, avoiding the 62-second CLI hang that produces Error 32.
    $hvFeatureNames = @(
        "Microsoft-Hyper-V-All",
        "Microsoft-Hyper-V",
        "Microsoft-Hyper-V-Management-Clients",
        "Microsoft-Hyper-V-Offline",
        "Microsoft-Hyper-V-Online"
    )
    foreach ($feat in $hvFeatureNames) {
        try {
            $featureInfo = Get-WindowsOptionalFeature -Path $installMountDir -FeatureName $feat -ErrorAction SilentlyContinue
            if ($featureInfo -and $featureInfo.State -notin @('Disabled','NonPresent')) {
                Write-Log -msg "Hyper-V: disabling feature '$feat' (state: $($featureInfo.State))"
                Disable-WindowsOptionalFeature -Path $installMountDir -FeatureName $feat -Remove -ErrorAction SilentlyContinue 2>&1 | Write-Log
            } elseif (-not $featureInfo) {
                Write-Log -msg "Hyper-V: feature '$feat' not found in image, skipping"
            } else {
                Write-Log -msg "Hyper-V: feature '$feat' already disabled/absent, skipping"
            }
        } catch {
            Write-Log -msg "Hyper-V: could not process feature '$feat': $_"
        }
    }

    # Disable Hyper-V services (batched reg import for speed)
    $hvSvcLines = @(
        'Windows Registry Editor Version 5.00',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\HvHost]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmickvpexchange]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicguestinterface]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicshutdown]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicheartbeat]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicvmsession]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicrdv]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmictimesync]',
        '"Start"=dword:00000004',
        '',
        '[HKEY_LOCAL_MACHINE\zSYSTEM\ControlSet001\Services\vmicvss]',
        '"Start"=dword:00000004'
    )
    $hvRegFile = "$env:TEMP\wid_hv_$([Guid]::NewGuid().ToString('N').Substring(0,8)).reg"
    ($hvSvcLines -join "`r`n") | Out-File -FilePath $hvRegFile -Encoding Unicode -NoNewline
    reg import $hvRegFile 2>&1 | Write-Log
    Remove-Item $hvRegFile -Force -ErrorAction SilentlyContinue

    # Remove Hyper-V packages -- use cached WindowsPackage list if available,
    # otherwise do a single query (not per-pattern)
    Wait-ForDismIdle -MaxWaitSeconds 15
    $hvPkgs = $null
    try {
        $hvPkgs = @(Get-WindowsPackage -Path $installMountDir -ErrorAction Stop | Where-Object { $_.PackageName -like "*Hyper-V*" -or $_.PackageName -like "*HyperV*" })
    } catch {
        Write-Log -msg "Hyper-V: Get-WindowsPackage failed: $_"
    }
    if ($hvPkgs) {
        Write-Log -msg "Hyper-V: removing $($hvPkgs.Count) Hyper-V package(s)"
        $hvPkgs | ForEach-Object {
            Invoke-DismFailsafe {Remove-WindowsPackage -Path $installMountDir -PackageName $_.PackageName} {dism /image:"$installMountDir" /Remove-Package /PackageName:$($_.PackageName) /NoRestart}
        }
    } else {
        Write-Log -msg "Hyper-V: no Hyper-V packages found to remove"
    }

    Write-Host ("[OK] Hyper-V removed") -ForegroundColor Green
}
