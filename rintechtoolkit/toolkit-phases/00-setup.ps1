# Windows ISO Customization Toolkit
# Author: shirayukimikoto and fujiwarasayo
# Date: 2026-06-03
# Menu-driven toolkit inspired by MSMG Toolkit, KernelOS, and Windows X-Lite.
#Requires -Version 5.0

param([string]$isoPath="", [string]$winEdition="", [string]$outputISO="", [string]$Recipe="")

# Admin check
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    # Use $script:entryScriptPath set by isoToolkit.ps1 before dot-sourcing.
    # $MyInvocation.MyCommand.Path here resolves to 00-setup.ps1, not isoToolkit.ps1.
    $relaunchScript = if ($script:entryScriptPath) { $script:entryScriptPath } else { $PSCommandPath }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $relaunchScript)
    $PSBoundParameters.GetEnumerator() | % {
        if ($_.Value -is [string] -and $_.Value) { $argList += "-$($_.Key)"; $argList += $_.Value }
    }
    Start-Process PowerShell -ArgumentList $argList -Verb RunAs; Exit
}

Clear-Host
Write-Host @"
  ==========================================
  |                                        |
  |     ISO CUSTOMIZATION TOOLKIT          |
  |     Windows ISO Modder v2              |
  |     by shirayukimikoto & fujiwarasayo  |
  |                                        |
  ==========================================
"@ -ForegroundColor Cyan

# =========================================== SETUP ===========================================
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path $MyInvocation.MyCommand.Path -Parent } else { (Get-Location).Path }
$toolkitRoot = Split-Path $scriptDir -Parent
$logFile = Join-Path $toolkitRoot 'toolkit_log.txt'
$errDir = Join-Path $toolkitRoot 'ErrorLogs'
$runTime = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$errLog = Join-Path $errDir "errors_$runTime.log"
if (-not (Test-Path $errDir)) { New-Item -ItemType Directory -Path $errDir -Force | Out-Null }

function LW { param([string]$m) Add-Content $logFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" }
function EL { param([string]$m,[string]$l="INFO") Add-Content $errLog "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [$l] $m" }

function Pick-File { param([string]$t="Select file",[string]$f="All files (*.*)|*.*")
    if (-not ('System.Windows.Forms.OpenFileDialog' -as [Type])) { Add-Type -AssemblyName System.Windows.Forms }
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = $t; $d.Filter = $f; $d.InitialDirectory = [Environment]::GetFolderPath("Desktop")
    if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $d.FileName } else { return "" }
}

function Pick-Folder { param([string]$t="Select folder",[string]$start="")
    if (-not ('System.Windows.Forms.FolderBrowserDialog' -as [Type])) { Add-Type -AssemblyName System.Windows.Forms }
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = $t; $d.ShowNewFolderButton = $true
    if ($start -and (Test-Path $start)) { $d.SelectedPath = $start }
    if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $d.SelectedPath } else { return "" }
}

# Load DISM module for AppX cmdlets (needed on some systems; aliases won't resolve without it)
Import-Module Dism -EA SilentlyContinue
$dismModuleAvailable = (Get-Module Dism -ListAvailable -EA SilentlyContinue) -or (Get-Command Get-ProvisionedAppxPackage -EA SilentlyContinue)

if (-not (Get-Command dism.exe -EA SilentlyContinue)) {
    Write-Host "[!] DISM is not available on this system. The toolkit requires DISM to function." -ForegroundColor Red
    Write-Host "DISM is included with Windows 8+ and can be installed on Windows 7 via the Windows ADK." -ForegroundColor Yellow
    Write-Host "Press Enter to exit..."; Read-Host
    Exit 1
}

# =========================================== STATE ===========================================
$isoFile = $isoPath
$destDir = ""; $mountDir = ""; $wimPath = ""; $sourceIndex = 1; $build = 0; $backupIso = ""
$outputFile = ""; $sourceLoaded = $false; $imageMounted = $false
$winVer = ""; $isWIM = $true
$script:headlessMode = $false; $script:recipeFile = $Recipe
if ($Recipe -and (Test-Path $Recipe)) {
    $script:headlessMode = $true
    $script:recipeFile = $Recipe
}

# Configurable work directory
$script:workRoot = if (Test-Path "$toolkitRoot\Work") { "$toolkitRoot\Work" } else { "$env:SystemDrive\ISOToolkit" }

# =========================================== DISK SPACE & PROGRESS ===========================================
function Test-HasFreeSpace {
    param([string]$path, [long]$requiredBytes)
    try {
        $resolved = (Resolve-Path $path -EA SilentlyContinue)
        if (-not $resolved) { return $true }
        $drive = [System.IO.DriveInfo]::new(([System.IO.Path]::GetPathRoot($resolved.Path)))
        return ($drive.AvailableFreeSpace -ge $requiredBytes)
    } catch { return $true }
}

function Write-Spinner {
    param([string]$message, [ScriptBlock]$scriptBlock)
    $frames = @('|','/','-','\'); $i = 0; $job = $null
    try {
        $job = Start-Job -ScriptBlock $scriptBlock
        while ($job.State -eq 'Running') {
            Write-Host "`r  $($frames[$i % 4]) $message" -NoNewline -ForegroundColor DarkGray
            Start-Sleep -Milliseconds 200; $i++
        }
        Write-Host "`r  "
        $result = Receive-Job $job
        if ($job.State -eq 'Failed') { throw $job.ChildJobs[0].JobStateInfo.Reason }
        return $result
    } finally { if ($job) { Remove-Job $job -Force -EA SilentlyContinue | Out-Null } }
}

