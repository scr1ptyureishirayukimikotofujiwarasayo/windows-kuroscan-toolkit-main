# customize/05e-tasks.ps1 — Scheduled Tasks Management + Post-Setup Script Injection

# Known telemetry/bloat scheduled task paths (relative to Windows\System32\Tasks\)
$script:TasksToDisable = @(
    # --- Telemetry / Data Collection ---
    @{Path="Microsoft\Windows\Application Experience";            Name="Microsoft Compatibility Appraiser";   Desc="Program telemetry / compatibility scan"}
    @{Path="Microsoft\Windows\Application Experience";            Name="ProgramDataUpdater";                  Desc="Application telemetry data upload"}
    @{Path="Microsoft\Windows\Application Experience";            Name="StartupAppTask";                      Desc="Startup app telemetry"}
    @{Path="Microsoft\Windows\Customer Experience Improvement Program"; Name="Consolidator";               Desc="CEIP data consolidation"}
    @{Path="Microsoft\Windows\Customer Experience Improvement Program"; Name="KernelCeipTask";             Desc="Kernel CEIP telemetry"}
    @{Path="Microsoft\Windows\Customer Experience Improvement Program"; Name="UsbCeip";                   Desc="USB CEIP telemetry"}
    @{Path="Microsoft\Windows\DiskDiagnostic";                   Name="Microsoft-Windows-DiskDiagnosticDataCollector"; Desc="Disk diagnostic data"}
    @{Path="Microsoft\Windows\DiskDiagnostic";                   Name="Microsoft-Windows-DiskDiagnosticResolver";     Desc="Disk diagnostic resolver"}
    @{Path="Microsoft\Windows\Feedback\Siuf";                    Name="DmClient";                            Desc="Feedback notifications"}
    @{Path="Microsoft\Windows\Feedback\Siuf";                    Name="DmClientOnScenarioDownload";          Desc="Feedback scenario download"}
    @{Path="Microsoft\Windows\Windows Error Reporting";          Name="QueueReporting";                      Desc="Error report queuing"}
    # --- Consumer / Bloat ---
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="HandleCommand";                       Desc="Device directory sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="HandleWnsCommand";                    Desc="Device directory WNS"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="IntegrityCheck";                      Desc="Device directory integrity"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="LocateCommandUserSession";            Desc="Device directory locate"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDeviceAccountChange";          Desc="Device account sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDeviceLocationRightsChange";   Desc="Device location sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDevicePeriodic24";            Desc="Device periodic sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDevicePolicyChange";          Desc="Device policy sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDeviceProtectionStateChange"; Desc="Device protection sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterDeviceSettingChange";          Desc="Device setting sync"}
    @{Path="Microsoft\Windows\DeviceDirectoryClient";            Name="RegisterUserDevice";                  Desc="User device registration"}
    @{Path="Microsoft\Windows\SettingSync";                     Name="BackgroundUploadTask";                 Desc="Settings sync background"}
    @{Path="Microsoft\Windows\SettingSync";                     Name="BackupTask";                          Desc="Settings sync backup"}
    @{Path="Microsoft\Windows\SettingSync";                     Name="NetworkStateChangeTask";              Desc="Settings sync network change"}
    @{Path="Microsoft\Windows\WindowsUpdate";                   Name="Scheduled Start";                     Desc="Update scheduled start (random wake)"}
    @{Path="Microsoft\Windows\WCM";                             Name="WiFiTask";                            Desc="Wi-Fi connection manager"}
    @{Path="Microsoft\Windows\Media Center";                    Name="mcupdate";                            Desc="Media Center update"}
    @{Path="Microsoft\Windows\Media Center";                    Name="ObjectStoreRecoveryTask";             Desc="Media Center recovery"}
    @{Path="Microsoft\Windows\Media Center";                    Name="PvrRecoveryTask";                     Desc="Media Center PVR recovery"}
    @{Path="Microsoft\Windows\Media Center";                    Name="PvrScheduleTask";                     Desc="Media Center PVR schedule"}
    @{Path="Microsoft\Windows\Media Center";                    Name="UpdateRecordPath";                    Desc="Media Center path update"}
    @{Path="Microsoft\Windows\Location";                        Name="Notifications";                       Desc="Location notifications"}
    @{Path="Microsoft\Windows\Location";                        Name="WindowsActionDialog";                 Desc="Location action dialog"}
    @{Path="Microsoft\Windows\Speech";                          Name="SpeechModelDownloadTask";             Desc="Speech model download"}
    @{Path="Microsoft\Windows\LanguageComponentsInstaller";      Name="Installation";                       Desc="Language component installer"}
    @{Path="Microsoft\Windows\LanguageComponentsInstaller";      Name="ReconcileLanguageResources";         Desc="Language resource reconcile"}
    @{Path="Microsoft\Windows\Time Zone";                        Name="SynchronizeTimeZone";                Desc="Time zone auto-sync"}
)

function Invoke-CustomizeTasks {
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Scheduled tasks require a WIM-based ISO." -ForegroundColor Yellow; return }

    Write-Host "`n  Scheduled Tasks Management" -ForegroundColor Cyan
    Write-Host "  Disable telemetry, data collection, and consumer bloat scheduled tasks." -ForegroundColor DarkGray
    Write-Host "  Task XML files will be deleted from the offline image.`n" -ForegroundColor DarkGray

    $flatItems = @($script:TasksToDisable | ForEach-Object { [PSCustomObject]@{Name=$_.Name; Path=$_.Path; Desc=$_.Desc} })
    $descs = @{}; $flatItems | ForEach-Object { $descs[$_.Name] = "$_ -- $($_.Desc)" }

    $result = Invoke-InteractiveSelector -title "Select Tasks to Disable" -items $flatItems -itemLabelProperty "Name" -descriptions $descs -pageSize 14
    $selected = @($result.Selected.GetEnumerator() | ? { $_.Value } | % { $result.Items[$_.Key] })
    if ($selected.Count -eq 0) { Write-Host "  No tasks selected." -ForegroundColor DarkGray; return }

    Write-Host "`n[!] This will DELETE the selected task XML files from the image." -ForegroundColor Yellow
    Write-Host "[!] Tasks can be recovered from a donor ISO if needed." -ForegroundColor Yellow
    $confirm = Read-Host "  Continue? [y/N]"
    if ($confirm -notmatch '^[yY](es)?$') { Write-Host "  Cancelled." -ForegroundColor DarkGray; return }

    $tasksDir = "$mountDir\Windows\System32\Tasks"
    $removed = 0; $notFound = 0
    foreach ($t in $selected) {
        $taskFile = Join-Path $tasksDir "$($t.Path)\$($t.Name)"
        if (Test-Path $taskFile) {
            Remove-Item $taskFile -Force -EA SilentlyContinue
            if (-not (Test-Path $taskFile)) {
                Write-Host "  [OK] $($t.Name)" -ForegroundColor Green; $removed++
            } else { Write-Host "  [!] Failed to delete: $($t.Name)" -ForegroundColor Red }
        } else { Write-Host "  [-] Not found: $($t.Name)" -ForegroundColor DarkGray; $notFound++ }
    }
    Write-Host "`n[OK] Removed $removed task(s), $notFound not found" -ForegroundColor Green
    LW "Scheduled tasks: removed $removed tasks ($notFound not found)"
}

function Invoke-CustomizePostSetup {
    if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }

    $base = if ($imageMounted) { $mountDir } else { $destDir }

    Write-Host "`n  Post-Setup Script Injection" -ForegroundColor Cyan
    Write-Host "  Inject scripts that run automatically after Windows installation or at logon.`n" -ForegroundColor DarkGray
    Write-Host "  1. SetupComplete.cmd    - Runs after setup with SYSTEM privileges (admin)" -ForegroundColor White
    Write-Host "  2. Startup script       - Runs at every user logon (Startup folder)" -ForegroundColor White
    Write-Host "  3. First-logon script   - Runs once per user at first logon (Active Setup)" -ForegroundColor White
    Write-Host "  4. RunOnce script       - Runs once at next logon then auto-removes" -ForegroundColor White
    Write-Host "  5. View/remove scripts  - List and remove previously injected scripts" -ForegroundColor White
    $mode = Read-Host "`n  Select mode (1/2/3/4/5)"

    switch ($mode) {
        "1" {
            if (-not $isWIM -and -not $imageMounted) { Write-Host "SetupComplete requires a mounted WIM image." -ForegroundColor Yellow; return }
            Write-Host "`n  SetupComplete.cmd" -ForegroundColor Cyan
            Write-Host "  This script runs after Windows setup finishes, before the login screen." -ForegroundColor DarkGray
            $src = Pick-File "Select script (.bat, .cmd, .ps1)" "Scripts (*.bat;*.cmd;*.ps1)|*.bat;*.cmd;*.ps1"
            if (-not $src) { Write-Host "  No file selected." -ForegroundColor Yellow; return }
            $setupScripts = "$base\Windows\Setup\Scripts"
            if (-not (Test-Path $setupScripts)) { New-Item -ItemType Directory -Path $setupScripts -Force | Out-Null }
            $dest = Join-Path $setupScripts "SetupComplete.cmd"
            if ($src -like "*.ps1") {
                "@echo off`r`npowershell.exe -ExecutionPolicy Bypass -File `"%~dp0SetupComplete.ps1`"`r`n" | Out-File $dest -Encoding ASCII
                Copy-Item $src "$setupScripts\SetupComplete.ps1" -Force
                Write-Host "  [PS1] Wrapped in SetupComplete.cmd -> calls SetupComplete.ps1" -ForegroundColor DarkGray
            } else {
                Copy-Item $src $dest -Force
            }
            if (Test-Path $dest) { Write-Host "`n[OK] SetupComplete.cmd injected -> $setupScripts" -ForegroundColor Green; LW "Post-setup: SetupComplete.cmd from $src" }
            else { Write-Host "[!] Failed to inject script" -ForegroundColor Red }
        }
        "2" {
            Write-Host "`n  Startup Script (runs at every logon)" -ForegroundColor Cyan
            $src = Pick-File "Select startup script" "Scripts (*.bat;*.cmd;*.ps1;*.vbs)|*.bat;*.cmd;*.ps1;*.vbs"
            if (-not $src) { Write-Host "  No file selected." -ForegroundColor Yellow; return }
            $startupDir = "$base\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup"
            if (-not (Test-Path $startupDir)) { New-Item -ItemType Directory -Path $startupDir -Force | Out-Null }
            $dest = Join-Path $startupDir (Split-Path $src -Leaf)
            Copy-Item $src $dest -Force
            if (Test-Path $dest) { Write-Host "`n[OK] Startup script injected -> $startupDir" -ForegroundColor Green; LW "Post-setup: startup script $src" }
            else { Write-Host "[!] Failed to inject script" -ForegroundColor Red }
        }
        "3" {
            if (-not $isWIM) { Write-Host "First-logon Active Setup requires a WIM-based ISO." -ForegroundColor Yellow; return }
            Write-Host "`n  First-Logon Script (runs once)" -ForegroundColor Cyan
            Write-Host "  Uses the Active Setup trick: runs once per user at first logon." -ForegroundColor DarkGray
            $src = Pick-File "Select first-logon script" "Scripts (*.bat;*.cmd;*.ps1;*.exe)|*.bat;*.cmd;*.ps1;*.exe"
            if (-not $src) { Write-Host "  No file selected." -ForegroundColor Yellow; return }
            $destName = Split-Path $src -Leaf
            $scriptDir = "$mountDir\Windows\Setup\Scripts"
            if (-not (Test-Path $scriptDir)) { New-Item -ItemType Directory -Path $scriptDir -Force | Out-Null }
            Copy-Item $src "$scriptDir\$destName" -Force
            reg query HKLM\zT_S 2>$null | Out-Null
            $hiveLoaded = ($LASTEXITCODE -eq 0)
            if (-not $hiveLoaded) {
                reg load HKLM\zT_S "$mountDir\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
                $hiveLoaded = ($LASTEXITCODE -eq 0)
            }
            if ($hiveLoaded) {
                $stub = if ($destName -like "*.ps1") { "powershell.exe -ExecutionPolicy Bypass -File `"C:\Windows\Setup\Scripts\$destName`"" }
                        else { "C:\Windows\Setup\Scripts\$destName" }
                reg add "HKLM\zT_S\Microsoft\Active Setup\Installed Components\ToolkitPostSetup" /v "StubPath" /t REG_SZ /d $stub /f 2>&1 | Out-Null
                reg add "HKLM\zT_S\Microsoft\Active Setup\Installed Components\ToolkitPostSetup" /v "Version" /t REG_SZ /d "1,0,0,0" /f 2>&1 | Out-Null
                reg unload HKLM\zT_S 2>&1 | Out-Null
                Write-Host "`n[OK] First-logon script injected (Active Setup)" -ForegroundColor Green
                Write-Host "  Script will run once per new user at first logon." -ForegroundColor DarkGray
                LW "Post-setup: first-logon script via Active Setup from $src"
            } else { Write-Host "[!] Failed to load SOFTWARE hive for Active Setup entry" -ForegroundColor Red; EL "Post-setup Active Setup: failed to load SOFTWARE" "ERROR" }
        }
        "4" {
            if (-not $isWIM) { Write-Host "RunOnce requires a WIM-based ISO for registry access." -ForegroundColor Yellow; return }
            Write-Host "`n  RunOnce Script (runs once at next logon, then auto-removes)" -ForegroundColor Cyan
            Write-Host "  The script runs with user privileges at the next logon." -ForegroundColor DarkGray
            Write-Host "  After execution, the registry entry is automatically deleted.`n" -ForegroundColor DarkGray
            Write-Host "  RunOnce target:" -ForegroundColor White
            Write-Host "    1. Current User (HKCU)  - runs for the default user profile" -ForegroundColor White
            Write-Host "    2. Local Machine (HKLM) - runs for any user who logs on" -ForegroundColor White
            $runOnceTarget = Read-Host "`n  Select target (1/2)"
            $src = Pick-File "Select RunOnce script" "Scripts (*.bat;*.cmd;*.ps1;*.exe)|*.bat;*.cmd;*.ps1;*.exe"
            if (-not $src) { Write-Host "  No file selected." -ForegroundColor Yellow; return }
            $destName = Split-Path $src -Leaf
            $scriptDir = "$mountDir\Windows\Setup\Scripts"
            if (-not (Test-Path $scriptDir)) { New-Item -ItemType Directory -Path $scriptDir -Force | Out-Null }
            Copy-Item $src "$scriptDir\$destName" -Force
            if ($runOnceTarget -eq "1") {
                reg load HKLM\zT_U "$mountDir\Users\Default\ntuser.dat" 2>&1 | Out-Null
                $hive = if ($LASTEXITCODE -eq 0) { "HKLM\zT_U" } else { $null }
                $regPath = "Software\Microsoft\Windows\CurrentVersion\RunOnce"
            } else {
                reg load HKLM\zT_S "$mountDir\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
                $hive = if ($LASTEXITCODE -eq 0) { "HKLM\zT_S" } else { $null }
                $regPath = "Microsoft\Windows\CurrentVersion\RunOnce"
            }
            if ($hive) {
                $command = if ($destName -like "*.ps1") { "powershell.exe -ExecutionPolicy Bypass -File `"C:\Windows\Setup\Scripts\$destName`"" }
                           else { "C:\Windows\Setup\Scripts\$destName" }
                reg add "$hive\$regPath" /v "ToolkitRunOnce" /t REG_SZ /d $command /f 2>&1 | Out-Null
                reg unload $hive 2>&1 | Out-Null
                Write-Host "`n[OK] RunOnce script injected (HKCU target)" -ForegroundColor Green
                LW "Post-setup: RunOnce script from $src (target=$runOnceTarget)"
            } else { Write-Host "[!] Failed to load registry hive" -ForegroundColor Red }
        }
        "5" {
            Write-Host "`n  Injected Scripts" -ForegroundColor Cyan
            $found = @()
            # Check SetupComplete
            if (Test-Path "$base\Windows\Setup\Scripts\SetupComplete.cmd") {
                $found += "SetupComplete.cmd -> $base\Windows\Setup\Scripts\SetupComplete.cmd"
            }
            # Check Startup folder
            $startupDir = "$base\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup"
            if (Test-Path $startupDir) {
                $startupFiles = Get-ChildItem $startupDir -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.bat','.cmd','.ps1','.vbs' }
                foreach ($sf in $startupFiles) { $found += "Startup: $($sf.Name)" }
            }
            if ($found.Count -eq 0) {
                Write-Host "  No injected scripts found." -ForegroundColor DarkGray
            } else {
                Write-Host "  Found $($found.Count) script(s):" -ForegroundColor Green
                for ($i=0; $i -lt $found.Count; $i++) { Write-Host "    $($i+1). $($found[$i])" }
                $remove = Read-Host "`n  Enter number to remove, or Enter to go back"
                $rm = 0; if ([int]::TryParse($remove, [ref]$rm) -and $rm -ge 1 -and $rm -le $found.Count) {
                    $entry = $found[$rm-1]
                    if ($entry -match 'SetupComplete') {
                        Remove-Item "$base\Windows\Setup\Scripts\SetupComplete.cmd" -Force -EA SilentlyContinue
                        Remove-Item "$base\Windows\Setup\Scripts\SetupComplete.ps1" -Force -EA SilentlyContinue
                        Write-Host "  [OK] SetupComplete removed" -ForegroundColor Green
                    } elseif ($entry -match 'Startup: (.+)') {
                        Remove-Item "$startupDir\$($matches[1])" -Force -EA SilentlyContinue
                        Write-Host "  [OK] $($matches[1]) removed" -ForegroundColor Green
                    } else {
                        Write-Host "  Cannot auto-remove this type. Delete it manually from the ISO." -ForegroundColor Yellow
                    }
                }
            }
        }
        default { Write-Host "  Invalid selection." -ForegroundColor Yellow }
    }
}

function Invoke-CustomizeTasks_Headless {
    $tasksDir = "$mountDir\Windows\System32\Tasks"
    $selected = @($script:TasksToDisable | Where-Object { $script:headlessTaskNames -contains $_.Name })
    foreach ($t in $selected) {
        $tf = Join-Path $tasksDir "$($t.Path)\$($t.Name)"
        if (Test-Path $tf) { Remove-Item $tf -Force -EA SilentlyContinue; LW "Headless task removed: $($t.Name)" }
    }
}
