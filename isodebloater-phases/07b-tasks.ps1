# ============================================================
# ENHANCED DEBLOAT: More Scheduled Tasks (guarded)
# ============================================================
if ($DoTaskCleanup) {
Write-Host ("`n[INFO] Disabling additional scheduled tasks...") -ForegroundColor Cyan
Write-Host "  Press [S] to skip remaining tasks" -ForegroundColor DarkGray
Write-Log -msg "Disabling additional scheduled tasks"
Start-SkipWatcher "Scheduled task cleanup"

$extraTasks = @(
    "Microsoft\Windows\Application Experience\StartupAppTask",
    "Microsoft\Windows\Application Experience\MareBackup",
    "Microsoft\Windows\Application Experience\AitAgent",
    "Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
    "Microsoft\Windows\Application Experience\ProgramDataUpdater",
    "Microsoft\Windows\Autochk\Proxy",
    "Microsoft\Windows\CloudExperienceHost\CreateObjectTask",
    "Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
    "Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask",
    "Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
    "Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector",
    "Microsoft\Windows\DiskFootprint\Diagnostics",
    "Microsoft\Windows\FileHistory\File History (maintenance mode)",
    "Microsoft\Windows\Application Experience\PcaPatchDbTask",
    "Microsoft\Windows\Flighting\FeatureConfig\ReconcileFeatures",
    "Microsoft\Windows\LanguageComponentsInstaller\Installation",
    "Microsoft\Windows\Location\Notifications",
    "Microsoft\Windows\Maintenance\WinSAT",
    "Microsoft\Windows\Maps\MapsUpdateTask",
    "Microsoft\Windows\MemoryDiagnostic\ProcessMemoryDiagnosticEvents",
    "Microsoft\Windows\MemoryDiagnostic\RunFullMemoryDiagnostic",
    "Microsoft\Windows\Mobile Broadband Accounts\MNO Metadata Parser",
    "Microsoft\Windows\PI\Sqm-Tasks",
    "Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem",
    "Microsoft\Windows\Registry\RegIdleBackup",
    "Microsoft\Windows\Speech\SpeechModelDownloadTask",
    "Microsoft\Windows\Sysmain\HybridDriveCachePrepopulate",
    "Microsoft\Windows\Sysmain\ResPriStaticDbSync",
    "Microsoft\Windows\Sysmain\WsSwapAssessmentTask",
    "Microsoft\Windows\Task Manager\Interactive",
    "Microsoft\Windows\Time Zone\SynchronizeTimeZone",
    "Microsoft\Windows\Time Synchronization\SynchronizeTime",
    "Microsoft\Windows\UPnP\UPnPHostConfig",
    "Microsoft\Windows\USB\Usb-Notifications",
    "Microsoft\Windows\WCM\WiFiTask",
    "Microsoft\Windows\Windows Error Reporting\QueueReporting",
    "Microsoft\Windows\Windows Filtering Platform\BfeOnServiceStartTypeChange",
    "Microsoft\Windows\Windows Media Sharing\UpdateLibrary",
    "Microsoft\Windows\WindowsColorSystem\Calibration Loader",
    "Microsoft\Windows\WindowsUpdate\Scheduled Start",
    "Microsoft\Windows\WlanSvc\WlanTask",
    "Microsoft\Windows\Work Folders\Work Folders Logon Synchronization",
    "Microsoft\Windows\Work Folders\Work Folders Maintenance Work"
)

$taskTotal = $extraTasks.Count
$taskIdx = 0
foreach ($taskPath in $extraTasks) {
    $taskIdx++
    $taskPercent = [math]::Floor(($taskIdx / $taskTotal) * 100)
    Write-Progress -Activity "Disabling Scheduled Tasks" -Status "Task $taskIdx/$taskTotal" -PercentComplete $taskPercent
    if ((Should-Skip)) {
        Write-Host "  [SKIPPED] Remaining $($taskTotal - $taskIdx + 1) tasks" -ForegroundColor Yellow
        Write-Log -msg "SKIPPED: $($taskTotal - $taskIdx + 1) tasks (user requested)"
        Write-ErrorLog -Message "Scheduled tasks: $($taskTotal - $taskIdx + 1) tasks skipped by user" -Level "SKIP" -Source "Tasks"
        break
    }
    $taskRegPath = "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\$taskPath"
    reg delete $taskRegPath /f 2>&1 | Write-Log
}
Write-Progress -Activity "Disabling Scheduled Tasks" -Completed

# Additional Widgets and WebExperience tasks
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Windows Feeds" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\WebExperience" /f 2>&1 | Write-Log
Stop-SkipWatcher

Write-Host ("[OK] Additional tasks disabled") -ForegroundColor Green
} else {
    Write-Log -msg "Additional scheduled task cleanup skipped"
}
