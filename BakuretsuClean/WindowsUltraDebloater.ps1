#Requires -Version 5.1
<#
.SYNOPSIS
    BakuretsuClean - a small, reversible live-Windows debloater.
.DESCRIPTION
    Removes curated consumer AppX packages, applies privacy policies, and disables
    telemetry services/tasks. Every change is written to a JSON change log that
    -Revert can replay. Microsoft Edge is intentionally never touched.
.PARAMETER Profile
    Safe (default), Balanced, or Aggressive.
.PARAMETER DryRun
    Show what would change without changing anything.
.PARAMETER Revert
    Replay the newest change log in -LogDir.
.PARAMETER NoRestorePoint
    Skip creating a system restore point.
.PARAMETER Yes
    Skip confirmation prompts.
.PARAMETER RemoveOneDrive
    Opt-in: uninstall OneDrive for the current user.
.PARAMETER LogDir
    Log/change-log directory. Default: %ProgramData%\BakuretsuClean\logs
.PARAMETER OwnerSid
    Internal: SID of the account that launched the script, forwarded through elevation.
.NOTES
    Windows 10 22H2 / Windows 11, Windows PowerShell 5.1, Administrator required.
#>
[CmdletBinding()]
param(
    [ValidateSet('Safe', 'Balanced', 'Aggressive')][string]$Profile = 'Safe',
    [switch]$DryRun, [switch]$Revert, [switch]$NoRestorePoint, [switch]$Yes, [switch]$RemoveOneDrive,
    [string]$LogDir = "$env:ProgramData\BakuretsuClean\logs",
    [Parameter(DontShow = $true)][string]$OwnerSid
)

$ErrorActionPreference = 'Continue'
$script:ToolName = 'BakuretsuClean'
$script:ToolVersion = '2.1.0'
$script:ScriptPath = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
$script:BoundParams = $PSBoundParameters
$script:SelectedProfile = $Profile
$script:DryRun = [bool]$DryRun
$script:AssumeYes = [bool]$Yes
$script:SkipRestorePoint = [bool]$NoRestorePoint
$script:WantOneDrive = [bool]$RemoveOneDrive
$script:LogFile = $null
$script:ChangeLogPath = $null
$script:ChangeLog = $null
$script:Plan = $null
$script:RunStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:RunPid = $PID
$script:WindowsCaption = 'Windows'
$script:Build = 0
$script:IsWin11 = $false
$script:Rank = @{ Safe = 0; Balanced = 1; Aggressive = 2 }
$script:Stats = @{ OK = 0; FAIL = 0; SKIP = 0; DRY = 0 }
$script:OwnerSid = if ($OwnerSid) { $OwnerSid } else { [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
$script:IsOwner = $true
$script:RevertCancelled = $false
$script:PerUserSkipped = $false

# --- output ---------------------------------------------------------------
function Write-Result {
    param([string]$Tag, [string]$Message)
    $color = switch ($Tag) { 'OK' { 'Green' } 'SKIP' { 'DarkGray' } 'FAIL' { 'Red' } 'DRY' { 'Magenta' } 'WARN' { 'Yellow' } default { 'Cyan' } }
    Write-Host ("[{0}] " -f $Tag) -NoNewline -ForegroundColor $color
    Write-Host $Message
    if ($script:LogFile) {
        Add-Content -LiteralPath $script:LogFile -Encoding UTF8 -ErrorAction SilentlyContinue `
            -Value ("[{0}][{1}] {2}" -f (Get-Date -Format 'HH:mm:ss'), $Tag, $Message)
    }
    switch ($Tag) { 'OK' { $script:Stats['OK']++ } 'FAIL' { $script:Stats['FAIL']++ } 'SKIP' { $script:Stats['SKIP']++ } 'DRY' { $script:Stats['DRY']++ } }
}

function Write-Section {
    param([string]$Title)
    Write-Host ''
    Write-Host ("=== {0} ===" -f $Title) -ForegroundColor Cyan
    if ($script:LogFile) { Add-Content -LiteralPath $script:LogFile -Encoding UTF8 -ErrorAction SilentlyContinue -Value ("`r`n=== {0} ===" -f $Title) }
}

function Read-HostSafe {
    param([string]$Prompt)
    if ([Console]::IsInputRedirected) {
        Write-Result 'WARN' 'No interactive console is attached. Re-run with -Yes to proceed without prompts.'
        return $null
    }
    return (Read-Host $Prompt)
}

# --- elevation / OS -------------------------------------------------------
function Test-IsAdmin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Restart-Elevated {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script:ScriptPath))
    foreach ($name in $script:BoundParams.Keys) {
        if ($name -eq 'OwnerSid') { continue }
        $value = $script:BoundParams[$name]
        if ($value -is [System.Management.Automation.SwitchParameter]) {
            if ($value.IsPresent) { $argList += ('-{0}' -f $name) }
        } else {
            $text = [string]$value
            if ($name -eq 'LogDir') { $text = $text.TrimEnd('\') }
            $argList += ('-{0}' -f $name)
            $argList += ('"{0}"' -f $text)
        }
    }
    $argList += '-OwnerSid'
    $argList += ('"{0}"' -f $script:OwnerSid)

    $startArgs = @{
        FilePath = 'powershell.exe'; Verb = 'RunAs'; ArgumentList = $argList
        Wait = $true; PassThru = $true; ErrorAction = 'Stop'
    }
    $cwd = (Get-Location).Path
    if (-not $cwd.StartsWith('\\')) { $startArgs['WorkingDirectory'] = $cwd }
    $process = Start-Process @startArgs
    return $process.ExitCode
}

function Get-WindowsInfo {
    $build = 0
    $caption = 'Windows'
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        if ($os.BuildNumber) { $build = [int]$os.BuildNumber }
        if ($os.Caption) { $caption = [string]$os.Caption }
    } catch {
        $build = [Environment]::OSVersion.Version.Build
    }
    if ($build -le 0) { throw 'Could not determine the Windows build number.' }
    if ($build -lt 19041) { throw "Windows build $build is too old. BakuretsuClean requires Windows 10 22H2 (build 19041 or newer) or Windows 11." }
    return [pscustomobject]@{ Build = $build; Caption = $caption; IsWin11 = ($build -ge 22000) }
}

function Test-OSCompatible { param([string]$OS = 'Any') if ($OS -eq 'Win11') { return $script:IsWin11 }; if ($OS -eq 'Win10') { return (-not $script:IsWin11) }; return $true }
function Format-SizeMB { param([long]$Bytes) return ('{0:N1} MB' -f ($Bytes / 1MB)) }

# --- change log -----------------------------------------------------------
function New-ChangeLog {
    $script:ChangeLogPath = if ($script:DryRun) { $null } else { Join-Path $LogDir ("changes-{0}-{1}.json" -f $script:RunStamp, $script:RunPid) }
    $script:ChangeLog = [ordered]@{
        tool = $script:ToolName; version = $script:ToolVersion; started = (Get-Date).ToString('o'); completed = $null
        status = 'running'; profile = $script:SelectedProfile; dryRun = $script:DryRun
        windows = [ordered]@{ caption = $script:WindowsCaption; build = $script:Build; win11 = $script:IsWin11 }
        ownerSid = $script:OwnerSid; perUserSkipped = $script:PerUserSkipped
        restorePoint = $null; registry = @(); services = @(); tasks = @(); appx = @(); oneDrive = $null; notes = @()
    }
}

function Save-ChangeLog {
    if ($script:DryRun -or -not $script:ChangeLogPath -or -not $script:ChangeLog) { return }
    $script:ChangeLog['completed'] = (Get-Date).ToString('o')
    $tmp = '{0}.tmp' -f $script:ChangeLogPath
    try {
        Set-Content -LiteralPath $tmp -Encoding UTF8 -ErrorAction Stop -Value ($script:ChangeLog | ConvertTo-Json -Depth 8)
        Move-Item -LiteralPath $tmp -Destination $script:ChangeLogPath -Force -ErrorAction Stop
    } catch { Write-Host ("[FAIL] Could not write change log: {0}" -f $_.Exception.Message) -ForegroundColor Red }
}

function Add-Record {
    param([string]$Kind, $Record)
    $script:ChangeLog[$Kind] += $Record
    Save-ChangeLog
}

function Get-ChangeLogCounts {
    param($Data)
    $registry = @($Data.registry | Where-Object { $null -ne $_ -and [string]$_.purpose -ne 'restorepoint-throttle' })
    $services = @($Data.services | Where-Object { $null -ne $_ })
    $tasks = @($Data.tasks | Where-Object { $null -ne $_ })
    $appx = @($Data.appx | Where-Object { $null -ne $_ })
    return [pscustomobject]@{
        Registry = $registry.Count; Services = $services.Count; Tasks = $tasks.Count; Appx = $appx.Count
        Total = ($registry.Count + $services.Count + $tasks.Count + $appx.Count)
    }
}

function Remove-OldLogs {
    param([string]$Pattern, [int]$Keep)
    $files = @(Get-ChildItem -LiteralPath $LogDir -Filter $Pattern -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($files.Count -le $Keep) { return }
    for ($i = $Keep; $i -lt $files.Count; $i++) { Remove-Item -LiteralPath $files[$i].FullName -Force -ErrorAction SilentlyContinue }
}

# --- target data ----------------------------------------------------------
$script:AppxNames = [ordered]@{
    Safe = @('Clipchamp.Clipchamp', 'Microsoft.BingNews', 'Microsoft.BingWeather', 'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.Getstarted', 'Microsoft.WindowsFeedbackHub')
    Balanced = @('Microsoft.BingSearch', 'Microsoft.MicrosoftOfficeHub', 'Microsoft.ZuneVideo', 'Microsoft.People', 'Microsoft.WindowsMaps', 'Microsoft.WindowsAlarms', 'Microsoft.Microsoft3DViewer', 'Microsoft.MixedReality.Portal', 'Microsoft.SkypeApp', 'Microsoft.Todos', 'Microsoft.PowerAutomateDesktop', 'Microsoft.MicrosoftJournal', 'Microsoft.Windows.DevHome', 'Microsoft.WindowsCommunicationsApps')
    Aggressive = @('Microsoft.GamingApp', 'Microsoft.XboxApp', 'Microsoft.XboxGameOverlay', 'Microsoft.XboxGamingOverlay', 'Microsoft.XboxSpeechToTextOverlay', 'Microsoft.Xbox.TCUI', 'MicrosoftTeams', 'Microsoft.YourPhone', 'Microsoft.549981C3F5F10', 'Microsoft.OutlookForWindows', 'MicrosoftCorporationII.QuickAssist', 'MicrosoftCorporationII.MicrosoftFamily', 'Microsoft.GetHelp', 'Microsoft.Copilot', 'Microsoft.Windows.Copilot', 'Microsoft.Windows.Ai.Copilot.Provider', 'Microsoft.Windows.CrossDevice')
}
$script:AppxOS = @{ 'Microsoft.Copilot' = 'Win11'; 'Microsoft.Windows.Copilot' = 'Win11'; 'Microsoft.Windows.Ai.Copilot.Provider' = 'Win11'; 'Microsoft.Windows.CrossDevice' = 'Win11' }

$script:ServiceSets = [ordered]@{
    Safe = @(@('DiagTrack', 3), @('dmwappushservice', 3), @('diagnosticshub.standardcollector.service', 3))
    Balanced = @(@('WMPNetworkSvc', 3), @('WpcMonSvc', 3), @('lfsvc', 3), @('MapsBroker', 3), @('RetailDemo', 3), @('WerSvc', 3))
    Aggressive = @(
        @('DiagTrack', 4), @('dmwappushservice', 4), @('diagnosticshub.standardcollector.service', 4),
        @('WMPNetworkSvc', 4), @('WpcMonSvc', 4), @('MapsBroker', 4), @('RetailDemo', 4), @('WerSvc', 4),
        @('wisvc', 4), @('PhoneSvc', 4), @('MessagingService', 4), @('PimIndexMaintenanceSvc', 4), @('BcastDVRUserService', 4),
        @('XblAuthManager', 4), @('XblGameSave', 4), @('XboxNetApiSvc', 4), @('WalletService', 4), @('DusmSvc', 4), @('TrkWks', 4)
    )
}

$script:TaskSets = [ordered]@{
    Safe = @(
        '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser', '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
        '\Microsoft\Windows\Autochk\Proxy', '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
        '\Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask', '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector', '\Microsoft\Windows\Feedback\Siuf\DmClient',
        '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload', '\Microsoft\Windows\Windows Error Reporting\QueueReporting'
    )
    Balanced = @(
        '\Microsoft\Windows\Application Experience\StartupAppTask', '\Microsoft\Windows\Application Experience\MareBackup',
        '\Microsoft\Windows\Application Experience\AitAgent', '\Microsoft\Windows\Application Experience\PcaPatchDbTask',
        '\Microsoft\Windows\CloudExperienceHost\CreateObjectTask', '\Microsoft\Windows\PI\Sqm-Tasks',
        '\Microsoft\Windows\Location\Notifications', '\Microsoft\Windows\Maps\MapsUpdateTask',
        '\Microsoft\Windows\Windows Media Sharing\UpdateLibrary'
    )
    Aggressive = @(
        '\Microsoft\Windows\DiskFootprint\Diagnostics', '\Microsoft\Windows\Flighting\FeatureConfig\ReconcileFeatures',
        '\Microsoft\Windows\Maintenance\WinSAT', '\Microsoft\Windows\MemoryDiagnostic\ProcessMemoryDiagnosticEvents',
        '\Microsoft\Windows\MemoryDiagnostic\RunFullMemoryDiagnostic', '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
        '\Microsoft\Windows\Sysmain\ResPriStaticDbSync', '\Microsoft\Windows\Sysmain\WsSwapAssessmentTask',
        '\Microsoft\Windows\Mobile Broadband Accounts\MNO Metadata Parser', '\Microsoft\Windows\USB\Usb-Notifications',
        '\Microsoft\Windows\UPnP\UPnPHostConfig', '\Microsoft\Windows\Speech\SpeechModelDownloadTask',
        '\Microsoft\XblGameSave\XblGameSaveTask'
    )
}

$script:RegSets = [ordered]@{
    Safe = @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'; Values = @{ DisabledByGroupPolicy = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Values = @{
            DisableWindowsConsumerFeatures = 1; DisableThirdPartySuggestions = 1; DisableSoftLanding = 1
            DisableWindowsSpotlightFeatures = 1; DisableTailoredExperiencesWithDiagnosticData = 1
        } }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Values = @{
            SilentInstalledAppsEnabled = 0; SystemPaneSuggestionsEnabled = 0
            'SubscribedContent-338388Enabled' = 0; 'SubscribedContent-338389Enabled' = 0; 'SubscribedContent-338393Enabled' = 0
            'SubscribedContent-353694Enabled' = 0; 'SubscribedContent-353696Enabled' = 0
        } }
    )
    Balanced = @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Values = @{
            AllowTelemetry = 1; AllowDeviceNameInTelemetry = 0; DoNotShowFeedbackNotifications = 1
        } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Values = @{
            AllowCortana = 0; AllowCortanaAboveLock = 0; AllowSearchToUseLocation = 0
            DisableWebSearch = 1; ConnectedSearchUseWeb = 0; BingSearchEnabled = 0
        } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Values = @{
            EnableActivityFeed = 0; PublishUserActivities = 0; UploadUserActivities = 0
        } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'; Values = @{ Disabled = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Values = @{ DODownloadMode = 0 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync'; Values = @{ DisableSettingSync = 2; DisableSettingSyncUserOverride = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Values = @{ DisableLocation = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\FindMyDevice'; Values = @{ AllowFindMyDevice = 0 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; OS = 'Win11'; Values = @{ TurnOffWindowsCopilot = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; OS = 'Win11'; Values = @{
            DisableAIDataAnalysis = 1; AllowRecallEnablement = 0; TurnOffSavingSnapshots = 1
        } }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\WindowsCopilot'; OS = 'Win11'; Values = @{ AllowCopilotRuntime = 0 } }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; OS = 'Win11'; Values = @{ ShowCopilotButton = 0 } }
    )
    Aggressive = @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Values = @{ DisableSearchBoxSuggestions = 1; HideRecentlyAddedApps = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Values = @{ DisableLockScreenSpotlightFeatures = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsInkWorkspace'; Values = @{ AllowWindowsInkWorkspace = 0 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Values = @{ AllowClipboardHistory = 0; AllowCrossDeviceClipboard = 0 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; OS = 'Win11'; Values = @{ RemoveMicrosoftCopilotApp = 1 } }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; OS = 'Win11'; Values = @{ DisableClickToDo = 1; DisableSettingsAgent = 1 } }
    )
}

$script:ProtectedAppx = @('Microsoft.VCLibs*', 'Microsoft.NET.Native*', 'Microsoft.UI.Xaml*', 'Microsoft.WindowsAppRuntime*',
    'Microsoft.Win32WebViewHost*', 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller',
    'Microsoft.Windows.ShellExperienceHost', 'Microsoft.Windows.StartMenuExperienceHost', 'Microsoft.Windows.Search',
    'Microsoft.Windows.Cortana', 'Microsoft.SecHealthUI', 'Microsoft.WindowsCalculator', 'Microsoft.Windows.Photos',
    'Microsoft.WindowsNotepad', 'Microsoft.WindowsTerminal', 'Microsoft.WindowsCamera', 'Microsoft.ScreenSketch',
    'Microsoft.MSPaint', 'Microsoft.Paint', 'Microsoft.XboxIdentityProvider')

$script:CriticalServices = @('wuauserv', 'WaaSMedicSvc', 'UsoSvc', 'BITS', 'WinDefend', 'WdNisSvc', 'Sense', 'mpssvc', 'BFE',
    'Dnscache', 'Dhcp', 'NlaSvc', 'netprofm', 'nsi', 'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'gpsvc', 'AppXSvc', 'ClipSVC',
    'StateRepository', 'EventLog', 'Schedule', 'Winmgmt', 'Power', 'PlugPlay', 'ProfSvc', 'UserManager', 'Themes',
    'Audiosrv', 'AudioEndpointBuilder', 'CryptSvc', 'TrustedInstaller', 'Spooler', 'LanmanServer',
    'LanmanWorkstation', 'WlanSvc', 'WwanSvc', 'TermService', 'seclogon', 'SENS', 'SystemEventsBroker', 'BrokerInfrastructure')

# --- plan (read-only) -----------------------------------------------------
function Test-ProtectedAppx { param([string]$Name) foreach ($p in $script:ProtectedAppx) { if ($Name -like $p) { return $true } }; return $false }

function Build-Plan {
    $rank = $script:Rank[$script:SelectedProfile]

    $allAppx = @()
    if ($script:IsOwner) {
        try { $allAppx = @(Get-AppxPackage -ErrorAction Stop) } catch { Write-Result 'FAIL' ("Get-AppxPackage failed: {0}" -f $_.Exception.Message) }
    }
    $prov = @()
    try { $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop) } catch { Write-Result 'WARN' ("Could not query provisioned packages: {0}" -f $_.Exception.Message) }

    $appx = @(); $seenCur = @{}; $seenProv = @{}
    foreach ($level in $script:AppxNames.Keys) {
        if ($script:Rank[$level] -gt $rank) { continue }
        foreach ($name in $script:AppxNames[$level]) {
            $os = if ($script:AppxOS.ContainsKey($name)) { $script:AppxOS[$name] } else { 'Any' }
            if (-not (Test-OSCompatible $os)) { continue }
            $current = @()
            foreach ($pkg in $allAppx) {
                if ($pkg.Name -notlike $name -or (Test-ProtectedAppx $pkg.Name) -or $seenCur.ContainsKey($pkg.PackageFullName)) { continue }
                $seenCur[$pkg.PackageFullName] = $true; $current += $pkg
            }
            $provisioned = @()
            foreach ($pkg in $prov) {
                if ($pkg.DisplayName -notlike $name -or (Test-ProtectedAppx $pkg.DisplayName) -or $seenProv.ContainsKey($pkg.PackageName)) { continue }
                $seenProv[$pkg.PackageName] = $true; $provisioned += $pkg
            }
            if ($current.Count -gt 0 -or $provisioned.Count -gt 0) {
                $appx += [pscustomobject]@{ Name = $name; Current = $current; Provisioned = $provisioned }
            }
        }
    }

    $services = @{}; $serviceOrder = @()
    foreach ($level in $script:ServiceSets.Keys) {
        if ($script:Rank[$level] -gt $rank) { continue }
        foreach ($pair in $script:ServiceSets[$level]) {
            $name = [string]$pair[0]
            if ($script:CriticalServices -contains $name) { continue }
            if (-not (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$name")) { continue }
            if (-not $services.ContainsKey($name)) { $serviceOrder += $name }
            $services[$name] = [pscustomobject]@{ Name = $name; Start = [int]$pair[1] }
        }
    }

    $tasks = @()
    $allTasks = @()
    try { $allTasks = @(Get-ScheduledTask -ErrorAction Stop) } catch { Write-Result 'FAIL' ("Get-ScheduledTask failed: {0}" -f $_.Exception.Message) }
    $taskMap = @{}
    foreach ($task in $allTasks) { $taskMap[($task.TaskPath + $task.TaskName).ToLowerInvariant()] = $task }
    $seenTasks = @{}
    foreach ($level in $script:TaskSets.Keys) {
        if ($script:Rank[$level] -gt $rank) { continue }
        foreach ($path in $script:TaskSets[$level]) {
            $key = $path.ToLowerInvariant()
            if ($seenTasks.ContainsKey($key)) { continue }
            $seenTasks[$key] = $true
            if (-not $taskMap.ContainsKey($key) -or $taskMap[$key].State -eq 'Disabled') { continue }
            $tasks += $path
        }
    }

    $registry = @{}; $regOrder = @()
    foreach ($level in $script:RegSets.Keys) {
        if ($script:Rank[$level] -gt $rank) { continue }
        foreach ($group in $script:RegSets[$level]) {
            if ($group.OS -and -not (Test-OSCompatible $group.OS)) { continue }
            if (-not $script:IsOwner -and $group.Path -like 'HKCU:*') { continue }
            $kind = if ($group.Kind) { [string]$group.Kind } else { 'DWord' }
            foreach ($name in $group.Values.Keys) {
                $key = ("{0}|{1}" -f $group.Path, $name).ToLowerInvariant()
                if (-not $registry.ContainsKey($key)) { $regOrder += $key }
                $registry[$key] = [pscustomobject]@{ Path = $group.Path; Name = $name; Value = $group.Values[$name]; Kind = $kind; OS = $group.OS }
            }
        }
    }

    $script:Plan = [pscustomobject]@{
        Appx = $appx
        Services = @($serviceOrder | ForEach-Object { $services[$_] })
        Tasks = $tasks
        Registry = @($regOrder | ForEach-Object { $registry[$_] })
    }
}

function Get-PlanCounts {
    $cur = 0; $prov = 0
    foreach ($item in $script:Plan.Appx) { $cur += @($item.Current).Count; $prov += @($item.Provisioned).Count }
    return [pscustomobject]@{
        AppxCurrent = $cur; AppxProvisioned = $prov
        Services = @($script:Plan.Services).Count; Tasks = @($script:Plan.Tasks).Count; Registry = @($script:Plan.Registry).Count
    }
}

# --- restore point --------------------------------------------------------
function New-BakuretsuRestorePoint {
    if ($script:SkipRestorePoint) { Write-Result 'SKIP' 'Restore point skipped (-NoRestorePoint).'; return }
    if ($script:DryRun) { Write-Result 'DRY' 'Would create a system restore point.'; return }

    $description = "BakuretsuClean $($script:SelectedProfile) $($script:RunStamp)"
    $keyPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $valueName = 'SystemRestorePointCreationFrequency'
    $keyExisted = Test-Path -LiteralPath $keyPath
    $oldValue = $null; $oldKind = $null; $created = $false; $err = $null

    $disableSr = $null
    try {
        $srKey = Get-Item -LiteralPath $keyPath -ErrorAction Stop
        if ($srKey.GetValueNames() -contains 'DisableSR') { $disableSr = [int]$srKey.GetValue('DisableSR') }
    } catch { }
    $protectionWasEnabled = ($null -ne $disableSr -and $disableSr -eq 0)

    try {
        if (-not $protectionWasEnabled) { Write-Result 'WARN' 'System Protection was off; enabling it for the restore point.' }
        try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop }
        catch { Write-Result 'WARN' ("Could not enable System Restore: {0}" -f $_.Exception.Message) }

        if ($keyExisted) {
            $key = Get-Item -LiteralPath $keyPath -ErrorAction Stop
            if ($key.GetValueNames() -contains $valueName) {
                $oldValue = $key.GetValue($valueName); $oldKind = $key.GetValueKind($valueName).ToString()
            }
        } else { New-Item -Path $keyPath -Force -ErrorAction Stop | Out-Null }

        New-ItemProperty -LiteralPath $keyPath -Name $valueName -Value 0 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        Add-Record 'registry' ([ordered]@{
            path = $keyPath; name = $valueName; existed = ($null -ne $oldValue); value = $oldValue
            kind = $oldKind; keyExisted = $keyExisted; purpose = 'restorepoint-throttle'
        })
        Checkpoint-Computer -Description $description -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        $created = $true
        Write-Result 'OK' ("Restore point created: {0}" -f $description)
    } catch { $err = $_.Exception.Message; Write-Result 'FAIL' ("Restore point failed: {0}" -f $err) }
    finally {
        try {
            if ($null -ne $oldValue) { New-ItemProperty -LiteralPath $keyPath -Name $valueName -Value $oldValue -PropertyType $oldKind -Force -ErrorAction Stop | Out-Null }
            else { Remove-ItemProperty -LiteralPath $keyPath -Name $valueName -ErrorAction SilentlyContinue }
        } catch { Write-Result 'WARN' ("Could not restore the restore-point throttle: {0}" -f $_.Exception.Message) }
    }

    $script:ChangeLog['restorePoint'] = [ordered]@{
        requested = $true; created = $created; description = $description; error = $err
        disableSr = $disableSr; protectionWasEnabled = $protectionWasEnabled
    }
    Save-ChangeLog
}

# --- appliers -------------------------------------------------------------
function Invoke-AppxPlan {
    if (@($script:Plan.Appx).Count -eq 0) { Write-Result 'SKIP' 'No targeted AppX packages are installed.'; return }
    foreach ($item in $script:Plan.Appx) {
        foreach ($pkg in $item.Current) {
            if ($script:DryRun) { Write-Result 'DRY' ("Would remove AppX {0}" -f $pkg.PackageFullName); continue }
            try {
                Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
                Add-Record 'appx' ([ordered]@{ name = $pkg.Name; fullName = $pkg.PackageFullName; provisioned = $false })
                Write-Result 'OK' ("Removed AppX {0}" -f $pkg.PackageFullName)
            } catch { Write-Result 'FAIL' ("Could not remove {0}: {1}" -f $pkg.Name, $_.Exception.Message) }
        }
        foreach ($pkg in $item.Provisioned) {
            if ($script:DryRun) { Write-Result 'DRY' ("Would remove provisioned package {0}" -f $pkg.PackageName); continue }
            try {
                Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
                Add-Record 'appx' ([ordered]@{ name = $pkg.DisplayName; fullName = $pkg.PackageName; provisioned = $true })
                Write-Result 'OK' ("Removed provisioned package {0}" -f $pkg.DisplayName)
            } catch { Write-Result 'FAIL' ("Could not remove provisioned {0}: {1}" -f $pkg.DisplayName, $_.Exception.Message) }
        }
    }
}

function Get-RegistryState {
    param([string]$Path, [string]$Name)
    $state = [pscustomobject]@{ KeyExists = $false; Exists = $false; Value = $null; Kind = $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $state }
    $state.KeyExists = $true
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($key.GetValueNames() -contains $Name) {
            $state.Exists = $true
            $state.Value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $state.Kind = $key.GetValueKind($Name).ToString()
        }
    } catch { }
    return $state
}

function Set-RegistryTarget {
    param($Target)
    $state = Get-RegistryState -Path $Target.Path -Name $Target.Name
    if ($state.Exists -and ([string]$state.Value -eq [string]$Target.Value) -and $state.Kind -eq $Target.Kind) {
        Write-Result 'SKIP' ("Already set: {0}\{1}" -f $Target.Path, $Target.Name); return
    }
    if ($script:DryRun) { Write-Result 'DRY' ("Would set {0}\{1} = {2}" -f $Target.Path, $Target.Name, $Target.Value); return }
    try {
        if (-not $state.KeyExists) { New-Item -Path $Target.Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -LiteralPath $Target.Path -Name $Target.Name -Value $Target.Value -PropertyType $Target.Kind -Force -ErrorAction Stop | Out-Null
        Add-Record 'registry' ([ordered]@{ path = $Target.Path; name = $Target.Name; existed = $state.Exists; value = $state.Value; kind = $state.Kind; keyExisted = $state.KeyExists })
        Write-Result 'OK' ("Set {0}\{1} = {2}" -f $Target.Path, $Target.Name, $Target.Value)
    } catch { Write-Result 'FAIL' ("Could not set {0}\{1}: {2}" -f $Target.Path, $Target.Name, $_.Exception.Message) }
}

function Set-ServiceTarget {
    param($Target)
    $keyPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$($Target.Name)"
    try {
        $key = Get-Item -LiteralPath $keyPath -ErrorAction Stop
        $prev = [int]$key.GetValue('Start', -1)
        if ($prev -lt 0) { Write-Result 'SKIP' ("No Start value: {0}" -f $Target.Name); return }
        if ($prev -eq 0 -or $prev -eq 1) { Write-Result 'SKIP' ("Boot/system service left alone: {0}" -f $Target.Name); return }
        if ($prev -eq $Target.Start) { Write-Result 'SKIP' ("Already at requested start type: {0}" -f $Target.Name); return }
        $prevDelayed = $null
        if ($key.GetValueNames() -contains 'DelayedAutostart') { $prevDelayed = [int]$key.GetValue('DelayedAutostart') }
        if ($script:DryRun) { Write-Result 'DRY' ("Would set service {0} Start={1}" -f $Target.Name, $Target.Start); return }

        Set-ItemProperty -LiteralPath $keyPath -Name Start -Value ([int]$Target.Start) -Type DWord -ErrorAction Stop
        Add-Record 'services' ([ordered]@{ name = $Target.Name; previousStart = $prev; previousDelayed = $prevDelayed; newStart = [int]$Target.Start })
        if ($Target.Start -eq 3 -or $Target.Start -eq 4) { Stop-Service -Name $Target.Name -Force -ErrorAction SilentlyContinue }
        Write-Result 'OK' ("Service {0}: Start {1} -> {2}" -f $Target.Name, $prev, $Target.Start)
    } catch { Write-Result 'FAIL' ("Could not change service {0}: {1}" -f $Target.Name, $_.Exception.Message) }
}

function Invoke-TaskPlan {
    if (@($script:Plan.Tasks).Count -eq 0) { Write-Result 'SKIP' 'No targeted scheduled tasks are enabled.'; return }
    foreach ($fullPath in $script:Plan.Tasks) {
        $idx = $fullPath.LastIndexOf('\')
        if ($idx -lt 1) { Write-Result 'FAIL' ("Invalid task path: {0}" -f $fullPath); continue }
        $taskPath = $fullPath.Substring(0, $idx + 1); $taskName = $fullPath.Substring($idx + 1)
        if ($script:DryRun) { Write-Result 'DRY' ("Would disable task {0}" -f $fullPath); continue }
        try {
            $task = Get-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction Stop
            if ($task.State -eq 'Disabled') { Write-Result 'SKIP' ("Task already disabled: {0}" -f $fullPath); continue }
            Disable-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction Stop | Out-Null
            Add-Record 'tasks' ([ordered]@{ path = $fullPath; previousEnabled = $true })
            Write-Result 'OK' ("Disabled task {0}" -f $fullPath)
        } catch { Write-Result 'FAIL' ("Could not disable task {0}: {1}" -f $fullPath, $_.Exception.Message) }
    }
}

# --- opt-in OneDrive ------------------------------------------------------
function Get-OneDriveShellFolders {
    $result = @()
    $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    if (-not (Test-Path -LiteralPath $path)) { return $result }
    try { $key = Get-Item -LiteralPath $path -ErrorAction Stop } catch { return $result }
    foreach ($name in @('Desktop', 'Personal', '{374DE290-123F-4565-9164-39C4925E467B}')) {
        if ($key.GetValueNames() -contains $name) {
            $value = [string]$key.GetValue($name, '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $result += [pscustomobject]@{ name = $name; value = $value }
        }
    }
    return $result
}

function Test-OneDriveKfm {
    foreach ($entry in @(Get-OneDriveShellFolders)) {
        if ($entry.value -match '(?i)\\OneDrive(\\|$)') { return $true }
    }
    $accounts = 'HKCU:\Software\Microsoft\OneDrive\Accounts'
    if (Test-Path -LiteralPath $accounts) {
        foreach ($sub in @(Get-ChildItem -LiteralPath $accounts -ErrorAction SilentlyContinue)) {
            $key = Get-Item -LiteralPath $sub.PSPath -ErrorAction SilentlyContinue
            if ($key -and ($key.GetValueNames() -contains 'UserFolder')) { return $true }
        }
    }
    return $false
}

function Invoke-OneDriveRemoval {
    if (-not $script:WantOneDrive) { $script:ChangeLog['notes'] += 'OneDrive not removed (use -RemoveOneDrive).'; return }
    if (-not $script:IsOwner) {
        Write-Result 'WARN' 'OneDrive removal skipped: the process is elevated as a different account.'
        $script:ChangeLog['oneDrive'] = [ordered]@{ removed = $false; skipped = 'not-owner'; note = 'Re-run from the account that owns the OneDrive install.' }
        Save-ChangeLog
        return
    }
    Write-Section 'OneDrive (opt-in)'
    $folders = @(Get-OneDriveShellFolders)
    if (Test-OneDriveKfm) {
        Write-Result 'FAIL' 'OneDrive Known Folder Move is active (Desktop/Documents/Pictures are redirected into OneDrive). Move them back to local folders in OneDrive settings, then re-run.'
        $script:ChangeLog['oneDrive'] = [ordered]@{ removed = $false; skipped = 'kfm'; shellFolders = $folders }
        Save-ChangeLog
        return
    }
    $setup = $null
    foreach ($candidate in @("$env:SystemRoot\SysWOW64\OneDriveSetup.exe", "$env:SystemRoot\System32\OneDriveSetup.exe")) {
        if (Test-Path -LiteralPath $candidate) { $setup = $candidate; break }
    }
    if (-not $setup) { Write-Result 'SKIP' 'OneDriveSetup.exe not found.'; return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would uninstall OneDrive using {0}" -f $setup); return }
    try {
        Get-Process -Name 'OneDrive' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $process = Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
        $code = $process.ExitCode
        $script:ChangeLog['oneDrive'] = [ordered]@{
            removed = ($code -eq 0); setup = $setup; exitCode = $code; shellFolders = $folders
            note = 'Reinstall from https://www.microsoft.com/microsoft-365/onedrive/download'
        }
        Save-ChangeLog
        if ($code -eq 0) { Write-Result 'OK' 'OneDrive uninstalled.' } else { Write-Result 'FAIL' ("OneDrive uninstall returned exit code {0}." -f $code) }
    } catch { Write-Result 'FAIL' ("OneDrive uninstall failed: {0}" -f $_.Exception.Message) }
}

# --- temp cleanup ---------------------------------------------------------
function Get-DirSize {
    param([string]$Path)
    $sum = [long]0
    try {
        foreach ($item in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($item.PSIsContainer) { $sum += Get-DirSize $item.FullName } else { $sum += [long]$item.Length }
        }
    } catch { }
    return $sum
}

function Clear-SafeDir {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path -LiteralPath $Path)) { Write-Result 'SKIP' ("{0} not found." -f $Label); return }
    $before = Get-DirSize $Path
    if ($before -le 0) { Write-Result 'SKIP' ("{0} is already empty." -f $Label); return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would clean {0}: {1}" -f $Label, (Format-SizeMB $before)); return }
    foreach ($child in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
        if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        Remove-Item -LiteralPath $child.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Result 'OK' ("Cleaned {0}: {1} freed" -f $Label, (Format-SizeMB ($before - (Get-DirSize $Path))))
}

function Clear-WindowsUpdateCache {
    $path = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    if (-not (Test-Path -LiteralPath $path)) { Write-Result 'SKIP' 'Windows Update cache not found.'; return }
    $before = Get-DirSize $path
    if ($before -le 0) { Write-Result 'SKIP' 'Windows Update cache is already empty.'; return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would clean Windows Update cache: {0}" -f (Format-SizeMB $before)); return }
    $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
    if (-not $wu) { Write-Result 'SKIP' 'Windows Update service not found; cache left alone.'; return }

    $names = @('wuauserv', 'bits', 'dosvc')
    $wasRunning = @{}
    foreach ($name in $names) {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        $wasRunning[$name] = [bool]($svc -and $svc.Status -eq 'Running')
    }
    if ($wasRunning['wuauserv']) {
        try { Stop-Service -Name 'wuauserv' -Force -ErrorAction Stop }
        catch { Write-Result 'SKIP' ("Could not stop Windows Update; cache left alone: {0}" -f $_.Exception.Message); return }
    }
    foreach ($name in @('bits', 'dosvc')) {
        if ($wasRunning[$name]) { Stop-Service -Name $name -Force -ErrorAction SilentlyContinue }
    }
    try {
        foreach ($child in @(Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue)) {
            if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            Remove-Item -LiteralPath $child.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Result 'OK' ("Cleaned Windows Update cache: {0} freed" -f (Format-SizeMB ($before - (Get-DirSize $path))))
    } catch { Write-Result 'FAIL' ("Windows Update cache cleanup failed: {0}" -f $_.Exception.Message) }
    finally {
        foreach ($name in $names) {
            if ($wasRunning[$name]) { Start-Service -Name $name -ErrorAction SilentlyContinue }
        }
    }
}

function Invoke-TempCleanup {
    Write-Section 'Temp and cache cleanup'
    $targets = @()
    if ($script:IsOwner -and $env:TEMP) { $targets += @{ Path = $env:TEMP; Label = 'User temp' } }
    elseif (-not $script:IsOwner) { Write-Result 'SKIP' 'User temp left alone: elevated as a different account.' }
    $targets += @{ Path = (Join-Path $env:SystemRoot 'Temp'); Label = 'Windows temp' }
    $seen = @{}
    foreach ($target in $targets) {
        if (-not $target.Path) { continue }
        $key = $target.Path.TrimEnd('\').ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        Clear-SafeDir -Path $target.Path -Label $target.Label
    }
    Clear-WindowsUpdateCache
}

# --- summary / confirm ----------------------------------------------------
function Show-TargetNames {
    $appx = @($script:Plan.Appx | ForEach-Object { $_.Name })
    if ($appx.Count -gt 0) { Write-Host ("  AppX: " + ($appx -join ', ')) }
    $services = @($script:Plan.Services | ForEach-Object { $_.Name })
    if ($services.Count -gt 0) { Write-Host ("  Services: " + ($services -join ', ')) }
    if (@($script:Plan.Tasks).Count -gt 0) {
        Write-Host '  Tasks:'
        foreach ($group in @($script:Plan.Tasks | Group-Object { $_.Substring(0, $_.LastIndexOf('\')) })) {
            $leaf = @($group.Group | ForEach-Object { $_.Substring($_.LastIndexOf('\') + 1) })
            Write-Host ("    {0}: {1}" -f $group.Name, ($leaf -join ', '))
        }
    }
    $registry = @($script:Plan.Registry | Group-Object { $_.Path })
    if ($registry.Count -gt 0) {
        Write-Host '  Registry:'
        foreach ($group in $registry) {
            $names = @($group.Group | ForEach-Object { $_.Name })
            Write-Host ("    {0}: {1}" -f $group.Name, ($names -join ', '))
        }
    }
}

function Show-ProfileWarnings {
    if ($script:SelectedProfile -ne 'Aggressive') { return }
    Write-Host '  Aggressive warnings:' -ForegroundColor Yellow
    Write-Host '   - Xbox sign-in, Game Pass, and multiplayer services are disabled and Xbox TCUI is removed.'
    Write-Host '   - The Xbox controller driver service (XboxGipSvc) is left alone.'
    Write-Host '   - Location services are off; automatic time zone can stop working.'
    Write-Host '   - Crash reporting (Windows Error Reporting) is off.'
    Write-Host '   - Consumer MicrosoftTeams is removed; work/school Teams (MSTeams) is not touched.'
}

function Show-Plan {
    $counts = Get-PlanCounts
    Write-Host ''
    Write-Host ("Profile: {0}" -f $script:SelectedProfile) -ForegroundColor White
    Write-Host ("Windows: {0} (build {1})" -f $script:WindowsCaption, $script:Build) -ForegroundColor White
    Write-Host ("  AppX (current user): {0}" -f $counts.AppxCurrent)
    Write-Host ("  AppX (provisioned):  {0}" -f $counts.AppxProvisioned)
    Write-Host ("  Services:            {0}" -f $counts.Services)
    Write-Host ("  Scheduled tasks:     {0}" -f $counts.Tasks)
    Write-Host ("  Registry values:     {0}" -f $counts.Registry)
    Write-Host ("  OneDrive removal:    {0}" -f $(if ($script:WantOneDrive) { 'yes (opt-in)' } else { 'no' }))
    if ($script:PerUserSkipped) { Write-Host '  Per-user changes:    skipped (elevated as a different account)' -ForegroundColor Yellow }
    Write-Host ''
    Show-TargetNames
    Show-ProfileWarnings
    Write-Host ''
}

function Confirm-Plan {
    if ($script:DryRun -or $script:AssumeYes) { return $true }
    $answer = Read-HostSafe 'Apply these changes? [y/N]'
    return ($null -ne $answer -and $answer -match '^(y|yes)$')
}

function Show-Summary {
    Write-Section 'Summary'
    if ($script:DryRun) { Write-Host 'Dry run: no changes were made.' -ForegroundColor Magenta }
    Write-Host ("Applied: {0}   Skipped: {1}   Failed: {2}" -f $script:Stats['OK'], $script:Stats['SKIP'], $script:Stats['FAIL'])
    if ($script:LogFile) { Write-Host ("Log file: {0}" -f $script:LogFile) }
    if (-not $script:DryRun -and $script:ChangeLogPath) {
        Write-Host ("Change log: {0}" -f $script:ChangeLogPath)
        Write-Host ''
        Write-Host 'Undo registry, service, and task changes with:' -ForegroundColor Yellow
        Write-Host ('  powershell -NoProfile -ExecutionPolicy Bypass -File "{0}" -Revert' -f $script:ScriptPath)
        Write-Host 'AppX packages cannot be restored automatically; reinstall from the Store if needed.' -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host 'Microsoft Edge was intentionally not touched (core component; removing it breaks WebView2, Store, and updates).' -ForegroundColor DarkGray
    Write-Host 'A reboot is recommended so service and task changes take full effect.' -ForegroundColor DarkGray
}

# --- revert ---------------------------------------------------------------
function Read-ChangeLogFile {
    param([string]$Path)
    try { return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop) }
    catch { return $null }
}

function Select-ChangeLog {
    $files = @(Get-ChildItem -LiteralPath $LogDir -Filter 'changes-*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($files.Count -eq 0) { Write-Result 'FAIL' ("No change logs found in {0}" -f $LogDir); return $null }

    $items = @()
    foreach ($file in $files) {
        $data = Read-ChangeLogFile -Path $file.FullName
        if ($null -eq $data) { Write-Result 'WARN' ("Skipping unreadable change log {0}" -f $file.Name); continue }
        $counts = Get-ChangeLogCounts $data
        $items += [pscustomobject]@{ File = $file; Path = $file.FullName; Data = $data; Counts = $counts; Records = $counts.Total }
    }
    if ($items.Count -eq 0) { Write-Result 'FAIL' 'No readable change logs found.'; return $null }

    $default = $items[0]
    foreach ($item in $items) {
        if ($item.Records -gt 0 -and $item.Data.status -eq 'completed') { $default = $item; break }
    }
    if ($default.Records -eq 0) {
        foreach ($item in $items) { if ($item.Records -gt 0) { $default = $item; break } }
    }
    if ($default.Records -eq 0) { Write-Result 'WARN' 'The selected change log contains no change records.' }

    if ($items.Count -eq 1 -or $script:AssumeYes -or $script:DryRun) { return $default }

    Write-Host 'Available change logs:' -ForegroundColor Cyan
    for ($i = 0; $i -lt $items.Count; $i++) {
        Write-Host ("  [{0}] {1}  {2}  status={3}  changes={4}" -f ($i + 1), $items[$i].File.Name, $items[$i].File.LastWriteTime, $items[$i].Data.status, $items[$i].Records)
    }
    $defaultIndex = 1
    for ($i = 0; $i -lt $items.Count; $i++) { if ([object]::ReferenceEquals($items[$i], $default)) { $defaultIndex = $i + 1; break } }
    $selection = Read-HostSafe ("Select a log number (default {0})" -f $defaultIndex)
    if ($null -eq $selection) { return $null }
    if ([string]::IsNullOrWhiteSpace($selection)) { $selection = [string]$defaultIndex }
    $index = 0
    if (-not [int]::TryParse($selection, [ref]$index) -or $index -lt 1 -or $index -gt $items.Count) { Write-Result 'FAIL' 'Invalid selection.'; return $null }
    return $items[$index - 1]
}

function Convert-RegValue {
    param($Value, [string]$Kind)
    switch ($Kind) {
        'DWord' { return [int]$Value } 'QWord' { return [long]$Value } 'Binary' { return [byte[]]$Value }
        'MultiString' { return [string[]]$Value } default { return [string]$Value }
    }
}

function Restore-RegRecord {
    param($Record)
    if ([string]$Record.kind -eq 'None' -or [string]$Record.kind -eq 'Unknown') {
        Write-Result 'SKIP' ("Unsupported registry kind '{0}' for {1}\{2}" -f $Record.kind, $Record.path, $Record.name)
        return
    }
    if ($script:DryRun) { Write-Result 'DRY' ("Would restore registry {0}\{1}" -f $Record.path, $Record.name); return }
    try {
        if ($Record.existed) {
            if (-not (Test-Path -LiteralPath $Record.path)) { New-Item -Path $Record.path -Force -ErrorAction Stop | Out-Null }
            $kind = if ($Record.kind) { [string]$Record.kind } else { 'String' }
            New-ItemProperty -LiteralPath $Record.path -Name $Record.name -Value (Convert-RegValue $Record.value $kind) -PropertyType $kind -Force -ErrorAction Stop | Out-Null
            Write-Result 'OK' ("Restored {0}\{1}" -f $Record.path, $Record.name)
        } else {
            if (Test-Path -LiteralPath $Record.path) {
                Remove-ItemProperty -LiteralPath $Record.path -Name $Record.name -ErrorAction SilentlyContinue
                if (-not $Record.keyExisted) {
                    $key = Get-Item -LiteralPath $Record.path -ErrorAction SilentlyContinue
                    if ($key) {
                        $names = @($key.GetValueNames())
                        $subKeys = @($key.GetSubKeyNames())
                        if ($names.Count -eq 0 -and $subKeys.Count -eq 0) {
                            Remove-Item -LiteralPath $Record.path -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
            }
            Write-Result 'OK' ("Removed {0}\{1}" -f $Record.path, $Record.name)
        }
    } catch { Write-Result 'FAIL' ("Could not restore {0}\{1}: {2}" -f $Record.path, $Record.name, $_.Exception.Message) }
}

function Restore-SvcRecord {
    param($Record)
    $keyPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$($Record.name)"
    if (-not (Test-Path -LiteralPath $keyPath)) { Write-Result 'SKIP' ("Service no longer exists: {0}" -f $Record.name); return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would restore service {0} Start={1}" -f $Record.name, $Record.previousStart); return }
    try {
        Set-ItemProperty -LiteralPath $keyPath -Name Start -Value ([int]$Record.previousStart) -Type DWord -ErrorAction Stop
        if ($null -ne $Record.previousDelayed) { Set-ItemProperty -LiteralPath $keyPath -Name DelayedAutostart -Value ([int]$Record.previousDelayed) -Type DWord -ErrorAction Stop }
        else { Remove-ItemProperty -LiteralPath $keyPath -Name DelayedAutostart -ErrorAction SilentlyContinue }
        if ([int]$Record.previousStart -eq 2 -or [int]$Record.previousStart -eq 3) {
            $svc = Get-Service -Name $Record.name -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -eq 'Stopped') { Start-Service -Name $Record.name -ErrorAction SilentlyContinue }
        }
        Write-Result 'OK' ("Restored service {0} to Start={1}" -f $Record.name, $Record.previousStart)
    } catch { Write-Result 'FAIL' ("Could not restore service {0}: {1}" -f $Record.name, $_.Exception.Message) }
}

function Restore-TaskRecord {
    param($Record)
    if (-not $Record.previousEnabled) { Write-Result 'SKIP' ("Task was already disabled: {0}" -f $Record.path); return }
    $idx = ([string]$Record.path).LastIndexOf('\')
    if ($idx -lt 1) { Write-Result 'FAIL' ("Invalid task path in log: {0}" -f $Record.path); return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would enable task {0}" -f $Record.path); return }
    try {
        Enable-ScheduledTask -TaskPath ([string]$Record.path).Substring(0, $idx + 1) -TaskName ([string]$Record.path).Substring($idx + 1) -ErrorAction Stop | Out-Null
        Write-Result 'OK' ("Enabled task {0}" -f $Record.path)
    } catch { Write-Result 'FAIL' ("Could not enable task {0}: {1}" -f $Record.path, $_.Exception.Message) }
}

function Restore-AppxRecord {
    param($Record)
    if ($Record.provisioned) { Write-Result 'SKIP' ("Provisioned package {0} must be re-added with DISM/Store." -f $Record.name); return }
    if (-not $Record.fullName) { Write-Result 'SKIP' ("No package full name recorded for {0}." -f $Record.name); return }
    if ($script:DryRun) { Write-Result 'DRY' ("Would re-register AppX {0}" -f $Record.name); return }
    $manifest = Join-Path $env:ProgramFiles ("WindowsApps\{0}\AppxManifest.xml" -f $Record.fullName)
    try {
        Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction Stop
        Write-Result 'OK' ("Re-registered AppX {0}" -f $Record.name)
    } catch { Write-Result 'FAIL' ("Could not re-register {0}; reinstall from the Microsoft Store: {1}" -f $Record.name, $_.Exception.Message) }
}

function Invoke-Revert {
    $selection = Select-ChangeLog
    if (-not $selection) { return }
    $file = $selection.Path
    $data = $selection.Data

    Write-Host ''
    Write-Host ("Change log: {0}" -f $file) -ForegroundColor White
    Write-Host ("Created:    {0}" -f $data.started)
    Write-Host ("Profile:    {0}   Status: {1}" -f $data.profile, $data.status)
    Write-Host ("Registry: {0}   Services: {1}   Tasks: {2}   AppX: {3}" -f $selection.Counts.Registry, $selection.Counts.Services, $selection.Counts.Tasks, $selection.Counts.Appx)

    if (-not $script:AssumeYes -and -not $script:DryRun) {
        $answer = Read-HostSafe 'Revert these changes? [y/N]'
        if ($null -eq $answer -or $answer -notmatch '^(y|yes)$') {
            Write-Result 'SKIP' 'Revert cancelled.'
            $script:RevertCancelled = $true
            return
        }
    }

    Write-Section 'Revert: registry'
    foreach ($record in @($data.registry)) { if ($null -ne $record) { Restore-RegRecord $record } }
    Write-Section 'Revert: services'
    foreach ($record in @($data.services)) { if ($null -ne $record) { Restore-SvcRecord $record } }
    Write-Section 'Revert: scheduled tasks'
    foreach ($record in @($data.tasks)) { if ($null -ne $record) { Restore-TaskRecord $record } }
    Write-Section 'Revert: AppX packages'
    foreach ($record in @($data.appx)) { if ($null -ne $record) { Restore-AppxRecord $record } }

    if ($data.oneDrive -and $data.oneDrive.removed) {
        Write-Host ''
        Write-Host 'OneDrive was removed in that run. Reinstall it from:' -ForegroundColor Yellow
        Write-Host '  https://www.microsoft.com/microsoft-365/onedrive/download'
    }
    if ($data.restorePoint -and $data.restorePoint.created) {
        Write-Host ''
        Write-Host ("A restore point was created before the original run: {0}" -f $data.restorePoint.description) -ForegroundColor Yellow
        Write-Host 'You can also use System Restore if the replay leaves anything behind.'
    }
    if ($data.restorePoint -and $data.restorePoint.protectionWasEnabled -eq $false) {
        if ($script:DryRun) {
            Write-Result 'DRY' 'Would turn System Protection off again for C:\ (it was off before the original run).'
        } else {
            try {
                Disable-ComputerRestore -Drive 'C:\' -ErrorAction Stop
                Write-Result 'OK' 'System Protection was off before the original run; disabled again for C:\.'
            } catch { Write-Result 'WARN' ("Could not disable System Protection again: {0}" -f $_.Exception.Message) }
        }
    }

    if (-not $script:DryRun) {
        if ($script:Stats['FAIL'] -eq 0) {
            try {
                Move-Item -LiteralPath $file -Destination ('{0}.reverted' -f $file) -Force -ErrorAction Stop
                Write-Host ("Change log archived: {0}.reverted" -f $file) -ForegroundColor DarkGray
            } catch { Write-Result 'WARN' ("Could not archive the change log: {0}" -f $_.Exception.Message) }
        } else {
            Write-Host 'Change log was kept so the failed revert can be retried.' -ForegroundColor Yellow
        }
    }
    Write-Host ''
    Write-Host ("Revert finished. Applied: {0}  Skipped: {1}  Failed: {2}" -f $script:Stats['OK'], $script:Stats['SKIP'], $script:Stats['FAIL'])
    Write-Host 'A reboot is recommended.' -ForegroundColor Yellow
}

# --- main -----------------------------------------------------------------
Write-Host ''
Write-Host ("  {0} v{1} - live Windows debloater" -f $script:ToolName, $script:ToolVersion) -ForegroundColor Cyan
Write-Host '  Safe by default. Every change is logged and reversible (except AppX).' -ForegroundColor DarkGray
Write-Host ''

if (-not (Test-IsAdmin)) {
    Write-Host 'Administrator rights are required. Requesting elevation...' -ForegroundColor Yellow
    try { exit (Restart-Elevated) }
    catch { Write-Host ("[FAIL] Elevation failed: {0}" -f $_.Exception.Message) -ForegroundColor Red; exit 1 }
}

$currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$script:IsOwner = ($currentSid -eq $script:OwnerSid)
if (-not $script:IsOwner) {
    $script:PerUserSkipped = $true
    Write-Host '[WARN] Elevated as a different administrator account than the one that launched this window.' -ForegroundColor Yellow
    Write-Host '       Per-user parts are skipped: HKCU policies, current-user AppX removal, OneDrive, and user temp.' -ForegroundColor Yellow
    Write-Host '       Run from the target account (or approve its own UAC prompt) for a full clean.' -ForegroundColor Yellow
    Write-Host ''
}

try { $info = Get-WindowsInfo } catch { Write-Host ("[FAIL] {0}" -f $_.Exception.Message) -ForegroundColor Red; exit 1 }
$script:Build = $info.Build; $script:WindowsCaption = $info.Caption; $script:IsWin11 = $info.IsWin11

if (-not $script:DryRun) {
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force -ErrorAction Stop | Out-Null }
        $LogDir = (Resolve-Path -LiteralPath $LogDir).Path
    } catch { Write-Host ("[FAIL] Could not create/access log directory {0}: {1}" -f $LogDir, $_.Exception.Message) -ForegroundColor Red; exit 1 }
    Remove-OldLogs -Pattern '*.log' -Keep 10
    Remove-OldLogs -Pattern 'changes-*.json' -Keep 10
    $script:LogFile = Join-Path $LogDir ("{0}-{1}.log" -f $(if ($Revert) { 'revert' } else { 'BakuretsuClean' }), $script:RunStamp)
}

Write-Host ("Windows: {0} (build {1})" -f $script:WindowsCaption, $script:Build) -ForegroundColor White
if ($script:LogFile) { Write-Host ("Log:     {0}" -f $script:LogFile) -ForegroundColor DarkGray }
else { Write-Host 'Log:     console only (-DryRun)' -ForegroundColor DarkGray }

if ($Revert) {
    Write-Host 'Mode:    Revert' -ForegroundColor Yellow
    if ($script:DryRun) { Write-Host 'Mode:    Dry run' -ForegroundColor Magenta }
    Invoke-Revert
    if ($script:RevertCancelled) { exit 2 }
    if ($script:Stats['FAIL'] -gt 0) { exit 1 }
    exit 0
}

New-ChangeLog
Write-Host ("Profile: {0}" -f $script:SelectedProfile) -ForegroundColor White
if ($script:DryRun) { Write-Host 'Mode:    Dry run (no changes will be made)' -ForegroundColor Magenta }

try { Build-Plan } catch { Write-Result 'FAIL' ("Could not build change plan: {0}" -f $_.Exception.Message); Show-Summary; exit 1 }
Show-Plan

if (-not (Confirm-Plan)) {
    Write-Result 'SKIP' 'Cancelled. No changes were made.'
    $script:ChangeLog['status'] = 'cancelled'
    $script:ChangeLog['notes'] += 'Run cancelled by user before applying changes.'
    if ((Get-ChangeLogCounts $script:ChangeLog).Total -eq 0) {
        if ($script:ChangeLogPath -and (Test-Path -LiteralPath $script:ChangeLogPath)) { Remove-Item -LiteralPath $script:ChangeLogPath -Force -ErrorAction SilentlyContinue }
        Write-Host 'No change log was kept (nothing was changed).'
    } else { Save-ChangeLog }
    exit 2
}

if (-not $script:DryRun -and -not $script:SkipRestorePoint) {
    Write-Host 'Creating restore point (can take a minute)...' -ForegroundColor Cyan
}
try { New-BakuretsuRestorePoint } catch { Write-Result 'FAIL' ("Restore point step failed: {0}" -f $_.Exception.Message) }

Write-Section 'AppX packages'
try { Invoke-AppxPlan } catch { Write-Result 'FAIL' ("AppX section failed: {0}" -f $_.Exception.Message) }
Write-Section 'Registry policies'
try { foreach ($target in $script:Plan.Registry) { Set-RegistryTarget $target } } catch { Write-Result 'FAIL' ("Registry section failed: {0}" -f $_.Exception.Message) }
Write-Section 'Services'
try { foreach ($target in $script:Plan.Services) { Set-ServiceTarget $target } } catch { Write-Result 'FAIL' ("Service section failed: {0}" -f $_.Exception.Message) }
Write-Section 'Scheduled tasks'
try { Invoke-TaskPlan } catch { Write-Result 'FAIL' ("Task section failed: {0}" -f $_.Exception.Message) }
try { Invoke-OneDriveRemoval } catch { Write-Result 'FAIL' ("OneDrive section failed: {0}" -f $_.Exception.Message) }
try { Invoke-TempCleanup } catch { Write-Result 'FAIL' ("Cleanup section failed: {0}" -f $_.Exception.Message) }

Write-Section 'Notes'
Write-Result 'INFO' 'Microsoft Edge is intentionally not modified.'
Write-Result 'INFO' 'Windows Update, Defender, BITS, RPC, networking, audio, and printing are not touched.'
$script:ChangeLog['notes'] += 'Microsoft Edge was intentionally not modified.'
$script:ChangeLog['notes'] += 'Critical services (Windows Update, Defender, BITS, RPC, networking, audio, Spooler) were not touched.'
$script:ChangeLog['status'] = 'completed'
Save-ChangeLog
Show-Summary
if ($script:Stats['FAIL'] -gt 0) { exit 1 }
exit 0
