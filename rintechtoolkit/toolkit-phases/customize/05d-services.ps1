# customize/05d-services.ps1 — Windows Services Configuration
# Set service startup types: 2=Automatic, 3=Manual, 4=Disabled

$script:ServicePresets = @{
    "Gaming" = @(
        @{Svc="Spooler";                   Desc="Print Spooler";                   Start=4}
        @{Svc="Fax";                       Desc="Windows Fax";                     Start=4}
        @{Svc="XboxNetApiSvc";             Desc="Xbox Live Networking";            Start=4}
        @{Svc="XblAuthManager";            Desc="Xbox Live Auth Manager";          Start=4}
        @{Svc="XblGameSave";               Desc="Xbox Live Game Save";             Start=4}
        @{Svc="TabletInputService";        Desc="Touch Keyboard / Handwriting";    Start=4}
        @{Svc="WSearch";                   Desc="Windows Search Indexer";          Start=4}
        @{Svc="MapsBroker";                Desc="Downloaded Maps Manager";         Start=4}
        @{Svc="lfsvc";                     Desc="Geolocation Service";             Start=4}
        @{Svc="BthAvctpSvc";              Desc="AVCTP Bluetooth Service";          Start=4}
        @{Svc="wlidsvc";                   Desc="Microsoft Account Sign-in";       Start=4}
        @{Svc="WMPNetworkSvc";             Desc="Windows Media Player Network";    Start=4}
        @{Svc="icssvc";                    Desc="Windows Mobile Hotspot";          Start=4}
        @{Svc="MessagingService";          Desc="Messaging Service";               Start=4}
        @{Svc="PimIndexMaintenanceSvc";    Desc="Contact Data Indexer";            Start=4}
        @{Svc="UnistoreSvc";              Desc="User Data Storage";                Start=4}
        @{Svc="UserDataSvc";              Desc="User Data Access";                 Start=4}
        @{Svc="OneSyncSvc";              Desc="Sync Host Service";                 Start=4}
        @{Svc="WpnService";               Desc="Windows Push Notifications";      Start=4}
    )
    "Privacy" = @(
        @{Svc="DiagTrack";                Desc="Connected User Experiences / Telemetry"; Start=4}
        @{Svc="dmwappushservice";         Desc="Device Management WAP Push";       Start=4}
        @{Svc="DoSvc";                     Desc="Delivery Optimization (P2P updates)"; Start=4}
        @{Svc="WSearch";                   Desc="Windows Search Indexer";          Start=4}
        @{Svc="RemoteRegistry";            Desc="Remote Registry";                  Start=4}
        @{Svc="RemoteAccess";              Desc="Routing and Remote Access";        Start=4}
        @{Svc="lfsvc";                     Desc="Geolocation Service";             Start=4}
        @{Svc="MapsBroker";                Desc="Downloaded Maps Manager";         Start=4}
        @{Svc="wlidsvc";                   Desc="Microsoft Account Sign-in";       Start=4}
        @{Svc="WpnService";               Desc="Windows Push Notifications";      Start=4}
        @{Svc="WerSvc";                    Desc="Windows Error Reporting";         Start=4}
        @{Svc="Wecsvc";                    Desc="Event Collector";                  Start=4}
        @{Svc="WMPNetworkSvc";             Desc="Windows Media Player Network";    Start=4}
        @{Svc="wisvc";                     Desc="Windows Insider Service";          Start=4}
        @{Svc="WpcMonSvc";                 Desc="Parental Controls";                Start=4}
    )
    "Security-Hardening" = @(
        @{Svc="WinRM";                     Desc="Windows Remote Management (WinRM)"; Start=4}
        @{Svc="RemoteRegistry";            Desc="Remote Registry";                  Start=4}
        @{Svc="RemoteAccess";              Desc="Routing and Remote Access";        Start=4}
        @{Svc="SessionEnv";                Desc="Remote Desktop Configuration";    Start=4}
        # NOTE: TermService (RDP) and Netlogon (AD domain join) are intentionally NOT disabled.
        # Disabling them breaks remote desktop access and Active Directory authentication respectively.
        @{Svc="lltdsvc";                   Desc="Link-Layer Topology Discovery";    Start=4}
        @{Svc="SharedAccess";              Desc="Internet Connection Sharing";     Start=4}
        @{Svc="SSDPSRV";                   Desc="SSDP Discovery";                   Start=4}
        @{Svc="upnphost";                  Desc="UPnP Device Host";                 Start=4}
        @{Svc="SstpSvc";                   Desc="SSTP VPN Service";                 Start=4}
        @{Svc="RasMan";                    Desc="Remote Access Connection Manager";Start=4}
        @{Svc="RasAuto";                   Desc="Remote Access Auto Connection";    Start=4}
        @{Svc="TapiSrv";                   Desc="Telephony";                        Start=4}
        @{Svc="NetTcpPortSharing";        Desc="Net.TCP Port Sharing";              Start=4}
    )
    "Manual-Optimize" = @(
        @{Svc="SysMain";                   Desc="SysMain (Superfetch)";             Start=3}
        @{Svc="FontCache";                Desc="Windows Font Cache";                Start=3}
        @{Svc="stisvc";                    Desc="Windows Image Acquisition";       Start=3}
        @{Svc="wisvc";                     Desc="Windows Insider Service";         Start=4}
        @{Svc="CDPSvc";                   Desc="Connected Devices Platform";        Start=4}
        @{Svc="CDPUserSvc";              Desc="Connected Devices Platform User";    Start=4}
        @{Svc="TroubleshootingSvc";       Desc="Recommended Troubleshooting";       Start=3}
    )
}

function Invoke-CustomizeServices {
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Services configuration requires a WIM-based ISO." -ForegroundColor Yellow; return }

    Write-Host "  Services Configuration" -ForegroundColor Cyan
    Write-Host "  Set Windows service startup types in the offline image." -ForegroundColor DarkGray
    Write-Host "  Start values: 2=Automatic  3=Manual  4=Disabled`n" -ForegroundColor DarkGray

    $presets = $script:ServicePresets.Keys | Sort-Object
    $presetItems = @($presets | ForEach-Object { [PSCustomObject]@{Name=$_; Count=$script:ServicePresets[$_].Count} })
    $descs = @{
        "Gaming" = "Disable print, fax, Xbox, search, Bluetooth, push notifications"
        "Privacy" = "Disable telemetry, delivery optimization, WAP push, geolocation, error reporting"
        "Security-Hardening" = "Disable remote desktop, WinRM, network discovery, UPnP, telephony"
        "Manual-Optimize" = "Set Superfetch/FontCache to Manual; disable Insider, Connected Devices"
    }

    $result = Invoke-InteractiveSelector -title "Select Service Presets" -items $presetItems -itemLabelProperty "Name" -descriptions $descs -pageSize 10
    $selectedPresets = @($result.Selected.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { $result.Items[$_.Key].Name })
    if ($selectedPresets.Count -eq 0) { Write-Host "  No presets selected." -ForegroundColor DarkGray; return }

    Write-Host "`n  Loading SYSTEM registry hive..." -ForegroundColor DarkGray
    reg query HKLM\zT_Y 2>$null | Out-Null
    $hiveLoaded = ($LASTEXITCODE -eq 0)
    if (-not $hiveLoaded) {
        reg load HKLM\zT_Y "$mountDir\Windows\System32\config\SYSTEM" 2>&1 | Out-Null
        $hiveLoaded = ($LASTEXITCODE -eq 0)
    }
    if (-not $hiveLoaded) { Write-Host "[!] Failed to load SYSTEM hive." -ForegroundColor Red; EL "Service config: failed to load SYSTEM" "ERROR"; return }

    $total = 0; $applied = 0; $skipped = 0
    $seen = @{}
    foreach ($presetName in $selectedPresets) {
        Write-Host "`n  [$presetName]" -ForegroundColor Cyan
        foreach ($svc in $script:ServicePresets[$presetName]) {
            $total++
            if ($seen[$svc.Svc]) { $skipped++; continue }
            $seen[$svc.Svc] = $true
            $regKey = "HKLM\zT_Y\ControlSet001\Services\$($svc.Svc)"
            reg query $regKey 2>$null | Out-Null
            $exists = ($LASTEXITCODE -eq 0)
            if (-not $exists) { Write-Host "    [-] $($svc.Svc) not found in image" -ForegroundColor DarkGray; $skipped++; continue }
            reg add $regKey /v Start /t REG_DWORD /d $svc.Start /f 2>&1 | Out-Null
            $label = @{2="Auto"; 3="Manual"; 4="Disabled"}[$svc.Start]
            Write-Host "    [OK] $($svc.Svc) -> $label  ($($svc.Desc))" -ForegroundColor Green
            $applied++
        }
    }
    reg unload HKLM\zT_Y 2>&1 | Out-Null
    Write-Host "`n[OK] Applied $applied service(s), $skipped skipped ($total total)" -ForegroundColor Green
    LW "Services configured: $applied changes from presets: $($selectedPresets -join ', ')"
}

function Invoke-CustomizeServices_Headless {
    reg load HKLM\zT_Y "$mountDir\Windows\System32\config\SYSTEM" 2>&1 | Out-Null
    $seen = @{}
    foreach ($p in $script:headlessServicePresets) {
        if ($script:ServicePresets[$p]) {
            foreach ($svc in $script:ServicePresets[$p]) {
                if ($seen[$svc.Svc]) { continue }; $seen[$svc.Svc] = $true
                reg add "HKLM\zT_Y\ControlSet001\Services\$($svc.Svc)" /v Start /t REG_DWORD /d $svc.Start /f 2>&1 | Out-Null
                LW "Headless service: $($svc.Svc) -> $($svc.Start)"
            }
        }
    }
    reg unload HKLM\zT_Y 2>&1 | Out-Null
}
