# ============================================================
# PHASE 00: Initialization
# Loads utility helpers, sets up logging, system info, ISO picker
# ============================================================

$scriptDirectory = Split-Path $PSScriptRoot -Parent

# Initialize logging paths BEFORE loading Helpers (Write-Log needs $logFilePath)
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
$logFilePath = Join-Path -Path $scriptDirectory -ChildPath 'logs\script_log.txt'
$errorLogDir = Join-Path -Path $scriptDirectory -ChildPath 'logs\ErrorLogs'
$runTimestamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$errorLogPath = Join-Path -Path $errorLogDir -ChildPath "errors_$runTimestamp.log"
$errorSummaryPath = Join-Path -Path $errorLogDir -ChildPath "summary_$runTimestamp.txt"

# Ensure log directories exist before any Write-Log call
$logDir = Join-Path -Path $scriptDirectory -ChildPath 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

# Load helper functions (logging, DISM wrappers, ownership, skip, network, image info)
. "$scriptDirectory\modules\Helpers.ps1"
Write-Log -msg "Helper module loaded"
$script:ErrorCount = 0
$script:WarnCount = 0
$script:ErrorItems = [System.Collections.ArrayList]::new()
$script:WarnItems = [System.Collections.ArrayList]::new()
$script:SkipItems = [System.Collections.ArrayList]::new()

if (-not (Test-Path $errorLogDir)) { New-Item -ItemType Directory -Path $errorLogDir -Force | Out-Null }
$transcript = "$env:TEMP\transcript_$(Get-Date -Format 'yyyyMMdd_HHmmss')_$([Guid]::NewGuid().ToString('N').Substring(0,8)).txt"
Start-Transcript $transcript -Append -ErrorAction SilentlyContinue 2>&1 | Out-Null

# Get system information
try { $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem }
catch { try { $osInfo = Get-WmiObject -Class Win32_OperatingSystem } catch { $osInfo = $null } }

$installDate = try { [System.Management.ManagementDateTimeConverter]::ToDateTime($osInfo.InstallDate).ToString() } catch { "N/A" }
$cmdLine = try { (Get-CimInstance Win32_Process -Filter "ProcessId = $PID").CommandLine } catch { "$($MyInvocation.MyCommand.Path)" }
$logEntry = if ($osInfo) { @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $cmdLine
- Windows Version: $($osInfo.Caption) $($osInfo.Version) (Build $($osInfo.BuildNumber))
- System Architecture: $($osInfo.OSArchitecture)
- Install Date: $installDate
- System Language: $((Get-Culture).DisplayName)
- Default Language: $((Get-UICulture).DisplayName)
- Windows Directory: $($env:windir)`n
"@ } else { @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $cmdLine
- Windows Version: (could not query)
- System Language: $((Get-Culture).DisplayName)
- Windows Directory: $($env:windir)`n
"@ }

$logEntry | Out-File -FilePath $logFilePath -Append

# GUI ISO picker
function Select-ISOFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = [Environment]::GetFolderPath("Desktop")
    $dialog.Filter = "ISO files (*.iso)|*.iso"
    $dialog.Title = "Select Windows ISO File"
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $dialog.FileName
    } else {
        return $null
    }
}

if ($isoPath) {$isoFilePath = $isoPath}
elseif (-not $isoFilePath) {$isoFilePath = Select-ISOFile}
if ($winEdition) { $winEdition = $winEdition.Trim() }
if ($null -eq $isoFilePath) {
    Write-Host "No file selected. Exiting Script" -ForegroundColor Red
    Write-Log -msg "No file selected"
    if (Test-Path function:\Pause) { Pause }
    throw 'Phase aborted by user/error exit'
}

Write-Host "`nSelected ISO file: " -NoNewline -ForegroundColor Cyan; Write-Host "$isoFilePath"
Write-Log -msg "ISO Path: $isoFilePath"
