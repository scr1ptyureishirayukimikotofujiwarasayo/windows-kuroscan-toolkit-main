# Windows ISO Debloater (Enhanced)
# Author: shirayukimikoto and fujiwarasayo
# Date: 2023-11-21 (Enhanced 2026-06-01, Modular 2026-06-07)
# Description: Advanced PSscript to create stripped Windows ISOs comparable to Windows X-Lite / KernelOS.
# Architecture: Dot-sources phases/ files in order. See phases/ directory for individual stages.
# Features: Speed-optimized (parallel file ops, reduced sleeps), live-phase WinSxS cleanup (Ultra mode)
# Fix guide: docs\MAINTENANCE.md  |  AI guide: AGENTS.md

param(
    [switch]$noPrompt,
    [string]$isoPath = "",
    [string]$winEdition = "",
    [string]$outputISO = "",
    [ValidateSet("yes", "no")]$useDISM = "",
    [ValidateSet("yes", "no")]$AppxRemove = "",
    [ValidateSet("yes", "no")]$CapabilitiesRemove = "",
    [ValidateSet("yes", "no")]$OnedriveRemove = "",
    [ValidateSet("yes", "no")]$EDGERemove = "",
    [ValidateSet("yes", "no")]$AIRemove = "",
    [ValidateSet("yes", "no")]$TPMBypass = "",
    [ValidateSet("yes", "no")]$UserFoldersEnable = "",
    [ValidateSet("yes", "no")]$ESDConvert = "",
    [ValidateSet("yes", "no")]$useOscdimg = "",
    [ValidateSet("yes", "no")]$DefenderRemove = "",
    [ValidateSet("yes", "no")]$WidgetsRemove = "",
    [ValidateSet("yes", "no")]$WinUpdateDisable = "",
    [ValidateSet("yes", "no")]$HyperVRemove = "",
    [ValidateSet("yes", "no")]$ExtremeDebloat = "",
    [ValidateSet("yes", "no")]$MicroMode = "",
    [ValidateSet("yes", "no")]$ServicesDisable = "",
    [ValidateSet("yes", "no")]$PerformanceTweaks = "",
    [ValidateSet("yes", "no")]$TaskCleanup = "",
    [ValidateSet("yes", "no")]$WinSxSCleanup = "",
    [ValidateSet("yes", "no")]$UseAutounattend = "",
    [ValidateSet("yes", "no")]$OOBEBypass = "",
    [switch]$SafeMode
)

# If -noPrompt is used, ensure required parameters are provided
if ($noPrompt) {
    $missing = @()
    if ([string]::IsNullOrWhiteSpace($isoPath))   { $missing += 'isoPath' }
    if ([string]::IsNullOrWhiteSpace($winEdition)) { $missing += 'winEdition' }
    if ([string]::IsNullOrWhiteSpace($outputISO))  { $missing += 'outputISO' }
    if ($missing) { Write-Error "When using -noPrompt, these parameters are required: $($missing -join ', ')"; Exit 1 }
    function Pause { }
}

# Administrator Privileges
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "This script must be run as Administrator. Re-launching with elevated privileges..." -ForegroundColor Yellow

    if ($isoPath -and -not [System.IO.Path]::IsPathRooted($isoPath)) {
        $resolved = Join-Path -Path $PSScriptRoot -ChildPath $isoPath | Resolve-Path -ErrorAction SilentlyContinue
        if ($resolved) { $isoPath = $resolved }
        else {
            $resolved = Join-Path -Path (Get-Location).Path -ChildPath $isoPath
            if (Test-Path $resolved) { $isoPath = (Get-Item $resolved).FullName }
        }
    }
    if ($outputISO -and -not [System.IO.Path]::IsPathRooted($outputISO)) {
        $outputISO = Join-Path -Path (Get-Location).Path -ChildPath $outputISO
        $outputISO = [System.IO.Path]::GetFullPath($outputISO)
    }

    $params = @()
    $PSBoundParameters.GetEnumerator() | ForEach-Object {
        if ($_.Value -is [switch] -and $_.Value) { $params += "-$($_.Key)" }
        elseif ($_.Value -is [string] -and $_.Value) {
            if ($_.Key -eq 'isoPath' -and $isoPath) { $params += "-$($_.Key)", "`"$isoPath`"" }
            elseif ($_.Key -eq 'outputISO' -and $outputISO) { $params += "-$($_.Key)", "`"$outputISO`"" }
            else { $params += "-$($_.Key)", "`"$($_.Value)`"" }
        }
    }
    $scriptPath = if ($MyInvocation.MyCommand.Path) { $MyInvocation.MyCommand.Path } else { $PSCommandPath }
    $argss = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" $($params -join ' ')"
    if (Get-Command wt -ErrorAction SilentlyContinue) { Start-Process wt "new-tab powershell.exe $argss" -Verb RunAs }
    else { Start-Process PowerShell $argss -Verb RunAs }
    Exit
}

Clear-Host
$asciiArt = @"
 _       ___           __                      _________ ____     ____       __    __            __
| |     / (_)___  ____/ /___ _      _______   /  _/ ___// __ \   / __ \___  / /_  / /___  ____ _/ /____  _____
| | /| / / / __ \/ __  / __ \ | /| / / ___/   / / \__ \/ / / /  / / / / _ \/ __ \/ / __ \/ __ `/ __/ _ \/ ___/
| |/ |/ / / / / / /_/ / /_/ / |/ |/ (__  )  _/ / ___/ / /_/ /  / /_/ /  __/ /_/ / / /_/ / /_/ / /_/  __/ /
|__/|__/_/_/ /_/\__,_/\____/|__/|__/____/  /___//____/\____/  /_____/\___/_.___/_/\____/\__,_/\__/\___/_/
                                                                                -By shirayukimikoto and fujiwarasayo
"@

Write-Host $asciiArt -ForegroundColor Cyan
Start-Sleep -Milliseconds 300
Write-Host "Starting Windows ISO Debloater Script..." -ForegroundColor Green
Start-Sleep -Milliseconds 300
Write-Host "`n*Important Notes: " -ForegroundColor Yellow
Write-Host "  1. Some prompts will appear during the process."
Write-Host "  2. Administrative privileges are required to run this script."
Write-Host "  3. Review the script beforehand to understand its actions."
Write-Host "  4. To whitelist a package, open the script and comment out the corresponding Packagename."
Write-Host "  5. Select the ISO to proceed."
Write-Host "  6. Press [S] during long operations to skip to the next step." -ForegroundColor Green

Start-Sleep -Milliseconds 300

# ============================================================
# GLOBAL ERROR TRAP -- saves crash log on fatal error
# ============================================================
trap {
    $crashDir = Join-Path $PSScriptRoot 'logs'
    if (-not (Test-Path $crashDir)) { New-Item -ItemType Directory -Path $crashDir -Force | Out-Null }
    $crashLog = Join-Path $crashDir 'crash.log'
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    $crashReport = @"
========================================
CRASH REPORT -- $ts
========================================
FATAL ERROR: $_
========================================
STACK TRACE:
$($_.ScriptStackTrace)
========================================
POWERSHELL `$ERROR DUMP ($($Error.Count) recent errors):
"@
    $last10 = @($Error | Select-Object -First 10)
    for ($e = 0; $e -lt $last10.Count; $e++) {
        $crashReport += "`n  [$e] $($last10[$e].Exception.Message)"
        $crashReport += "`n      $($last10[$e].ScriptStackTrace -replace '\r?\n', '`n      ')"
    }
    $crashReport += "`n`n========================================`n"
    Add-Content $crashLog $crashReport -ErrorAction SilentlyContinue

    if (Test-Path variable:logFilePath) {
        Add-Content $logFilePath "`n[$ts] FATAL: Unhandled crash - $_" -ErrorAction SilentlyContinue
    }
    if (Test-Path variable:errorLogPath) {
        Add-Content $errorLogPath "[$ts] [CRASH] $_`n$($_.ScriptStackTrace)" -ErrorAction SilentlyContinue
    }

    Write-Host "`n========================================" -ForegroundColor Red
    Write-Host "  FATAL SCRIPT ERROR -- crash log saved:" -ForegroundColor Red
    Write-Host "  $crashLog" -ForegroundColor Yellow
    Write-Host "  $_" -ForegroundColor Red
    Write-Host "========================================" -ForegroundColor Red
    if (Test-Path variable:installMountDir) {
        try { dism /unmount-image /mountdir:"$installMountDir" /discard 2>&1 | Out-Null } catch {}
    }
    if (Test-Path variable:isoFilePath) {
        try { Dismount-DiskImage -ImagePath $isoFilePath 2>&1 | Out-Null } catch {}
    }
    if (-not $noPrompt) { Pause }
    Exit 1
}

# ============================================================
# PHASE LIST
# ============================================================
$phasesDir = "$PSScriptRoot\isodebloater-phases"
$script:RunStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

$phaseList = @(
    @{File="00-init.ps1";          Name="Initialization (logging, helpers, ISO picker)"; Id="init"},
    @{File="01a-mount-prep.ps1";   Name="ISO Prep (backup, mount, drive letter, cleanup, robocopy)"; Id="mount_prep"},
    @{File="01b-mount-wim.ps1";    Name="WIM Mount (ESD/WIM detection, mount, verification)"; Id="wim_mount"},
    @{File="01c-detect.ps1";       Name="Image Detection (Get-WimDetails, language, build, LTSC)"; Id="detect"},
    @{File="02a-menu.ps1";         Name="Mode Menu & Selection (SafeMode gate, presets, manual, cascades, conflicts, LTSC, ESD)"; Id="menu"},
    @{File="03-packages.ps1";      Name="Package Removal (config, Remove-Packages, execution)"; Id="packages"},
    @{File="04a-onedrive-edge.ps1"; Name="OneDrive & Edge Removal"; Id="onedrive_edge"},
    @{File="04b-ai-reg.ps1"; Name="AI Removal & Registry Loading"; Id="ai_reg"},
    @{File="05-tweaks.ps1";        Name="System Tweaks (registry tweaks, tasks, TPM, user folders)"; Id="tweaks"},
    @{File="06-services.ps1";      Name="Services & Performance (services, performance, WU, Widgets, Hyper-V)"; Id="services"},
    @{File="07a-defender.ps1";     Name="Defender Removal (services, policies, files, tasks, RunOnce)"; Id="defender"},
    @{File="07b-tasks.ps1";        Name="Additional Scheduled Tasks Cleanup"; Id="tasks"},
    @{File="07c-winsxs.ps1";       Name="WinSxS Cleanup"; Id="winsxs"},
    @{File="07d-privacy.ps1";      Name="Privacy Tweaks (activity history, location, Cortana, sync, etc)"; Id="privacy"},
    @{File="08a-micro.ps1"; Name="Micro Mode (WinRE, WU, fonts, WinSxS, reg tweaks)"; Id="micro"},
    @{File="08b-oobe.ps1"; Name="OOBE Bypass (SetupComplete.cmd injection)"; Id="oobe"},
    @{File="08d-unload-cleanup.ps1"; Name="Registry Unload & Image Cleanup"; Id="cleanup"},
    @{File="09a-health.ps1"; Name="ISO Health Check & Repair"; Id="health"},
    @{File="09b-export.ps1"; Name="WIM Export (Unmount, ESD/WIM, Validation)"; Id="export"},
    @{File="09c-build.ps1"; Name="ISO Build (OSCDIMG download, oscdimg/IMAPI2FS)"; Id="build"},
    @{File="09d-verify.ps1"; Name="ISO Verification & Cleanup"; Id="verify"}
)

# ============================================================
# PHASE EXECUTION LOOP
# ============================================================
$totalPhases = $phaseList.Count
$phaseNum = 0
foreach ($phase in $phaseList) {
    $phaseNum++
    $phaseIndex = $phaseNum - 1

    $phaseFile = Join-Path $phasesDir $phase.File
    $phaseSw = [System.Diagnostics.Stopwatch]::StartNew()

    $startMsg = "PHASE [$phaseNum/$totalPhases] START: $($phase.Name)"
    if (Test-Path variable:logFilePath) {
        Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - ========================================" -ErrorAction SilentlyContinue
        Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $startMsg" -ErrorAction SilentlyContinue
    }
    Write-Host "`n--- Phase ${phaseNum}/${totalPhases}: $($phase.Name) ---" -ForegroundColor Cyan

    try {
        . $phaseFile
        $phaseSw.Stop()
        $elapsed = [math]::Round($phaseSw.Elapsed.TotalSeconds, 1)
        $doneMsg = "PHASE [$phaseNum/$totalPhases] DONE: $($phase.Name) (${elapsed}s)"
        if (Test-Path variable:logFilePath) {
            Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $doneMsg" -ErrorAction SilentlyContinue
        }
        Write-Host "  [OK] Completed in ${elapsed}s" -ForegroundColor Green
    } catch {
        $phaseSw.Stop()
        $elapsed = [math]::Round($phaseSw.Elapsed.TotalSeconds, 1)
        $failMsg = "PHASE [$phaseNum/$totalPhases] FAILED: $($phase.Name) (${elapsed}s) -- $_"
        if (Test-Path variable:logFilePath) {
            Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $failMsg" -ErrorAction SilentlyContinue
        }
        if (Test-Path variable:errorLogPath) {
            Add-Content $errorLogPath "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [PHASE-FAIL] Phase $phaseNum '$($phase.Name)' -- $_`n$($_.ScriptStackTrace)" -ErrorAction SilentlyContinue
        }
        Write-Host "`n  [FAILED] Phase ${phaseNum}: $($phase.Name)" -ForegroundColor Red
        Write-Host "  Error: $_" -ForegroundColor Red

        if ($noPrompt) {
            Write-Host "  -noPrompt active -- cannot ask user. Exiting." -ForegroundColor Red
            throw
        }

        Write-Host ""
        Write-Host "  What would you like to do?" -ForegroundColor Yellow
        Write-Host "    [1] Skip this section and continue debloating" -ForegroundColor White
        Write-Host "    [2] Exit" -ForegroundColor White
        Write-Host ""

        $choice = Read-Host "  Choice (1-2)"
        if ($choice -eq '2') {
            Write-Host "  Exiting by user request." -ForegroundColor Yellow
            if (Test-Path variable:logFilePath) {
                Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - User chose to exit after phase failure" -ErrorAction SilentlyContinue
            }
            throw
        }
        Write-Host "  [SKIPPED] Continuing without phase $phaseNum." -ForegroundColor Yellow
        if (Test-Path variable:logFilePath) {
            Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - User chose to skip failed phase and continue" -ErrorAction SilentlyContinue
        }
        if (Test-Path variable:errorLogPath) {
            Add-Content $errorLogPath "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [SKIPPED] User chose to skip phase $phaseNum after failure" -ErrorAction SilentlyContinue
        }
    }
}

$script:RunStopwatch.Stop()
$totalElapsed = [math]::Round($script:RunStopwatch.Elapsed.TotalMinutes, 1)
if (Test-Path variable:logFilePath) {
    Add-Content $logFilePath "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - ALL PHASES COMPLETE -- Total runtime: ${totalElapsed}min" -ErrorAction SilentlyContinue
}
Write-Host "`n[ALL DONE] Total runtime: ${totalElapsed}min" -ForegroundColor Green
