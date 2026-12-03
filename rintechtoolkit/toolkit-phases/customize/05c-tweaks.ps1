# customize/05c-tweaks.ps1 — Built-in system tweaks (privacy, performance, UI, explorer, services)
# Each tweak: Name, Description, Category, and registry entries (Path, Name, Type, Value, Hive)
# Hive: "HKLM_SOFTWARE", "HKLM_SYSTEM", "HKCU_DEFAULT" (ntuser.dat)

$script:TweakList = @(
    # ---- PRIVACY ----
    @{Name="DisableTelemetry";          Desc="Disable telemetry & data collection";           Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\DataCollection"; Name="AllowTelemetry"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\DataCollection"; Name="DoNotShowFeedbackNotifications"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableActivityHistory";    Desc="Disable activity history / timeline";            Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Policies\System"; Name="EnableActivityFeed"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\CurrentVersion\Policies\System"; Name="PublishUserActivities"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\CurrentVersion\Policies\System"; Name="UploadUserActivities"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableAdvertisingID";      Desc="Disable advertising ID for apps";                Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\AdvertisingInfo"; Name="Enabled"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableCortana";            Desc="Disable Cortana / web search from taskbar";       Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\Windows Search"; Name="AllowCortana"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\Windows Search"; Name="AllowSearchToUseLocation"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\Windows Search"; Name="BingSearchEnabled"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\Windows Search"; Name="CortanaConsent"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableLocationTracking";   Desc="Disable location services and tracking";          Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\LocationAndSensors"; Name="DisableLocation"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
        @{Path="Microsoft\Windows\LocationAndSensors"; Name="DisableLocationScripting"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableWiFiSense";          Desc="Disable Wi-Fi Sense (credential sharing)";         Cat="Privacy"; Entries=@(
        @{Path="Microsoft\WcmSvc\wifinetworkmanager\config"; Name="AutoConnectAllowedOEM"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableFindMyDevice";       Desc="Disable Find My Device";                          Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\FindMyDevice"; Name="LocationSyncEnabled"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableTailoredExperiences"; Desc="Disable tailored experiences / recommendations";  Cat="Privacy"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Privacy"; Name="TailoredExperiences"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    # ---- PERFORMANCE ----
    @{Name="DisableVisualEffects";      Desc="Disable visual effects (animations, shadows)";    Cat="Performance"; Entries=@(
        @{Path="Control Panel\Desktop"; Name="UserPreferencesMask"; Type="BINARY"; Value=[byte[]]@(0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00); Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableTransparency";       Desc="Disable acrylic/transparency effects";            Cat="Performance"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Themes\Personalize"; Name="EnableTransparency"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="EnableGameMode";            Desc="Enable Windows Game Mode";                        Cat="Performance"; Entries=@(
        @{Path="Microsoft\GameBar"; Name="AllowAutoGameMode"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
        @{Path="Microsoft\GameBar"; Name="AutoGameModeEnabled"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableStartupDelay";       Desc="Disable startup app delay (faster boot)";         Cat="Performance"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Serialize"; Name="StartupDelayInMSec"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableFullscreenOptimizations"; Desc="Disable fullscreen optimizations for games"; Cat="Performance"; Entries=@(
        @{Path="System\GameConfigStore"; Name="GameDVR_Enabled"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
        @{Path="System\GameConfigStore"; Name="GameDVR_FSEBehaviorMode"; Type="DWORD"; Value=2; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableBackgroundApps";     Desc="Disable background apps from running";            Cat="Performance"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"; Name="GlobalUserDisabled"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )},
    # ---- EXPLORER / UI ----
    @{Name="ShowFileExtensions";        Desc="Show file extensions in Explorer";                Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="HideFileExt"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="ShowHiddenFiles";           Desc="Show hidden files and folders";                   Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="Hidden"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
    )},
    @{Name="ShowSuperHiddenFiles";      Desc="Show protected operating system files";           Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="ShowSuperHidden"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
    )},
    @{Name="ExplorerOpenToThisPC";      Desc="Open File Explorer to This PC instead of Quick Access"; Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="LaunchTo"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableQuickAccess";        Desc="Disable Quick Access recent files/folders";       Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer"; Name="ShowRecent"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
        @{Path="Microsoft\Windows\CurrentVersion\Explorer"; Name="ShowFrequent"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableTaskbarNews";        Desc="Disable News & Interests on taskbar";             Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Feeds"; Name="ShellFeedsTaskbarViewMode"; Type="DWORD"; Value=2; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableTaskbarChat";        Desc="Disable Chat / Teams icon on taskbar";            Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="TaskbarMn"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableTaskbarWidgets";     Desc="Disable Widgets button on taskbar";               Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="TaskbarDa"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableTaskView";           Desc="Disable Task View button on taskbar";             Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="ShowTaskViewButton"; Type="DWORD"; Value=0; Hive="HKCU_DEFAULT"}
    )},
    @{Name="SmallTaskbarIcons";         Desc="Use small taskbar icons";                         Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="TaskbarSmallIcons"; Type="DWORD"; Value=1; Hive="HKCU_DEFAULT"}
    )},
    @{Name="ClassicContextMenu";        Desc="Restore classic right-click context menu (Win11)"; Cat="Explorer"; Entries=@(
        @{Path="Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"; Name=""; Type="REG_SZ"; Value=""; Hive="HKCU_DEFAULT"}
    )},
    @{Name="DisableLockScreen";         Desc="Disable lock screen (go straight to login)";      Cat="Explorer"; Entries=@(
        @{Path="Microsoft\Windows\Personalization"; Name="NoLockScreen"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableStickyKeys";         Desc="Disable Sticky / Filter / Toggle Keys prompt";    Cat="Explorer"; Entries=@(
        @{Path="Control Panel\Accessibility\StickyKeys"; Name="Flags"; Type="REG_SZ"; Value="506"; Hive="HKCU_DEFAULT"}
        @{Path="Control Panel\Accessibility\ToggleKeys"; Name="Flags"; Type="REG_SZ"; Value="58"; Hive="HKCU_DEFAULT"}
        @{Path="Control Panel\Accessibility\FilterKeys"; Name="Flags"; Type="REG_SZ"; Value="122"; Hive="HKCU_DEFAULT"}
    )},
    # ---- RIGHT-CLICK MENU ----
    @{Name="AddOpenWithNotepad";        Desc='Add "Open with Notepad" to context menu';         Cat="ContextMenu"; Entries=@(
        @{Path="Software\Classes\*\shell\Open with Notepad\command"; Name=""; Type="REG_SZ"; Value="notepad.exe %1"; Hive="HKCU_DEFAULT"}
    )},
    @{Name="AddOpenPowershellHere";     Desc='Add "Open PowerShell here" to folder context menu'; Cat="ContextMenu"; Entries=@(
        @{Path="Software\Classes\Directory\shell\OpenPSHere\command"; Name=""; Type="REG_SZ"; Value="powershell.exe -NoLogo -NoExit"; Hive="HKCU_DEFAULT"}
    )},
    @{Name="AddTakeOwnership";          Desc='Add "Take Ownership" to context menu';            Cat="ContextMenu"; Entries=@(
        @{Path="Software\Classes\*\shell\TakeOwnership"; Name=""; Type="REG_SZ"; Value="Take Ownership"; Hive="HKCU_DEFAULT"}
        @{Path="Software\Classes\*\shell\TakeOwnership\command"; Name=""; Type="REG_SZ"; Value='cmd.exe /c takeown /f \"%1\" && icacls \"%1\" /grant *S-1-5-32-544:F'; Hive="HKCU_DEFAULT"}
    )},
    # ---- SYSTEM / SERVICES ----
    @{Name="DisableHibernate";          Desc="Disable hibernation (deletes hiberfil.sys)";       Cat="System"; Entries=@(
        @{Path="ControlSet001\Control\Power"; Name="HibernateEnabled"; Type="DWORD"; Value=0; Hive="HKLM_SYSTEM"}
    )},
    @{Name="DisableFastStartup";        Desc="Disable fast startup (hybrid shutdown)";           Cat="System"; Entries=@(
        @{Path="ControlSet001\Control\Session Manager\Power"; Name="HiberbootEnabled"; Type="DWORD"; Value=0; Hive="HKLM_SYSTEM"}
    )},
    @{Name="EnableLongPaths";           Desc="Enable Win32 long path support (260+ chars)";      Cat="System"; Entries=@(
        @{Path="ControlSet001\Control\FileSystem"; Name="LongPathsEnabled"; Type="DWORD"; Value=1; Hive="HKLM_SYSTEM"}
    )},
    @{Name="DisableUACForAdmins";       Desc="Disable UAC consent prompt for administrators";    Cat="System"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\Policies\System"; Name="ConsentPromptBehaviorAdmin"; Type="DWORD"; Value=0; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableWindowsUpdateRestart"; Desc="Disable forced restart after Windows Update";    Cat="System"; Entries=@(
        @{Path="Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update"; Name="NoAutoRebootWithLoggedOnUsers"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )},
    @{Name="DisableErrorReporting";     Desc="Disable Windows Error Reporting";                  Cat="System"; Entries=@(
        @{Path="Microsoft\Windows\Windows Error Reporting"; Name="Disabled"; Type="DWORD"; Value=1; Hive="HKLM_SOFTWARE"}
    )}
)

function Invoke-CustomizeTweaks {
    param([string]$mnt=$mountDir)
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Tweaks require a WIM-based ISO." -ForegroundColor Yellow; return }

    $cats = $script:TweakList | Group-Object -Property Cat | Sort-Object Name
    $flatItems = @($script:TweakList)
    $descs = @{}
    $script:TweakList | ForEach-Object { $descs[$_.Name] = $_.Desc }

    Write-Host "  Built-in Tweaks Database" -ForegroundColor Cyan
    Write-Host "  Categories: $(($cats | ForEach-Object { $_.Name }) -join ', ')" -ForegroundColor DarkGray
    Write-Host "  Use SPACE to toggle, ENTER to apply selected tweaks.`n" -ForegroundColor DarkGray

    $result = Invoke-InteractiveSelector -title "Select Tweaks to Apply" -items $flatItems -itemLabelProperty "Name" -descriptions $descs -pageSize 14
    $selected = @($result.Selected.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { $result.Items[$_.Key] })
    if ($selected.Count -eq 0) { Write-Host "  No tweaks selected." -ForegroundColor DarkGray; return }

    Write-Host "`n  Loading registry hives..." -ForegroundColor DarkGray
    $hiveDefs = @(
        @{Key="HKLM\zT_S"; File="$mnt\Windows\System32\config\SOFTWARE"; Loaded=$false},
        @{Key="HKLM\zT_Y"; File="$mnt\Windows\System32\config\SYSTEM";   Loaded=$false}
    )
    $hcuLoaded = $false
    $ntUser = "$mnt\Users\Default\ntuser.dat"

    foreach ($h in $hiveDefs) {
        if (Test-Path $h.File) {
            reg query $h.Key 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) {
                reg load $h.Key $h.File 2>&1 | Out-Null
                $h.Loaded = ($LASTEXITCODE -eq 0)
            } else { $h.Loaded = $true }
        }
    }
    if (Test-Path $ntUser) {
        reg load HKLM\zT_U $ntUser 2>&1 | Out-Null
        $hcuLoaded = ($LASTEXITCODE -eq 0)
    }

    $applied = 0; $failed = 0
    foreach ($t in $selected) {
        Write-Host "  [$($t.Cat)] $($t.Name)" -ForegroundColor DarkGray
        $tweakOk = $true
        foreach ($e in $t.Entries) {
            $regKey = ""
            switch ($e.Hive) {
                "HKLM_SOFTWARE" { $regKey = "HKLM\zT_S\$($e.Path)" }
                "HKLM_SYSTEM"   { $regKey = "HKLM\zT_Y\$($e.Path)" }
                "HKCU_DEFAULT"  { $regKey = "HKLM\zT_U\$($e.Path)" }
            }
            if (-not $regKey) {
                Write-Host "    [!] Unknown hive '$($e.Hive)' for entry '$($e.Name)'" -ForegroundColor Red
                EL "Unknown hive for tweak $($t.Name)/$($e.Name): $($e.Hive)" "WARN"
                $tweakOk = $false; continue
            }
            if ($e.Type -eq "BINARY") {
                $hex = ($e.Value | ForEach-Object { "{0:X2}" -f $_ }) -join ','
                reg add $regKey /v $e.Name /t REG_BINARY /d $hex /f 2>&1 | Out-Null
            } else {
                reg add $regKey /v $e.Name /t $e.Type /d $e.Value /f 2>&1 | Out-Null
            }
            if ($LASTEXITCODE -ne 0) {
                Write-Host "    [!] reg add failed for '$($e.Name)' (exit $LASTEXITCODE) - hive may not be loaded" -ForegroundColor Yellow
                EL "reg add failed: $regKey / $($e.Name) (exit: $LASTEXITCODE)" "WARN"
                $tweakOk = $false
            }
        }
        if ($tweakOk) { $applied++; LW "Tweak applied: $($t.Name) ($($t.Cat))" }
        else { $failed++ }
    }

    if ($applied -eq 0 -and $failed -gt 0) { Write-Host "  [!] All tweaks failed. Check that the image is mounted and hives are accessible." -ForegroundColor Red }
    elseif ($failed -gt 0) { Write-Host "[!] $applied tweak(s) applied, $failed failed (see above / ErrorLogs)" -ForegroundColor Yellow }
    else { Write-Host "[OK] Applied $applied tweak(s)" -ForegroundColor Green }

    # Unload hives
    foreach ($h in $hiveDefs) { if ($h.Loaded) { reg unload $h.Key 2>&1 | Out-Null } }
    if ($hcuLoaded) { reg unload HKLM\zT_U 2>&1 | Out-Null }
}

function Invoke-CustomizeTweaks_Headless {
    $selected = @($script:TweakList | Where-Object { $script:headlessTweakNames -contains $_.Name })
    if ($selected.Count -eq 0) { return }
    $mnt = $mountDir
    reg query HKLM\zT_S 2>$null | Out-Null; if ($LASTEXITCODE -ne 0) { reg load HKLM\zT_S "$mnt\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null }
    reg query HKLM\zT_Y 2>$null | Out-Null; if ($LASTEXITCODE -ne 0) { reg load HKLM\zT_Y "$mnt\Windows\System32\config\SYSTEM" 2>&1 | Out-Null }
    reg load HKLM\zT_U "$mnt\Users\Default\ntuser.dat" 2>&1 | Out-Null
    foreach ($t in $selected) {
        foreach ($e in $t.Entries) {
            $regKey = switch ($e.Hive) { "HKLM_SOFTWARE" { "HKLM\zT_S\$($e.Path)" } "HKLM_SYSTEM" { "HKLM\zT_Y\$($e.Path)" } "HKCU_DEFAULT" { "HKLM\zT_U\$($e.Path)" } }
            if ($e.Type -eq "BINARY") { $hex = ($e.Value | % { "{0:X2}" -f $_ }) -join ','; reg add $regKey /v $e.Name /t REG_BINARY /d $hex /f 2>&1 | Out-Null }
            else { reg add $regKey /v $e.Name /t $e.Type /d $e.Value /f 2>&1 | Out-Null }
        }
        LW "Headless tweak: $($t.Name)"
    }
    reg unload HKLM\zT_S 2>&1 | Out-Null; reg unload HKLM\zT_Y 2>&1 | Out-Null; reg unload HKLM\zT_U 2>&1 | Out-Null
}
