Write-Host ("`n[INFO] Unloading Registry...") -ForegroundColor Cyan
Write-Log -msg "Unloading registry"

[GC]::Collect()
[GC]::WaitForPendingFinalizers()

$unloadFailed = @()

foreach ($hive in @('zCBS_SOFTWARE','zCOMPONENTS','zDEFAULT','zNTUSER','zSOFTWARE','zSYSTEM')) {
    reg query "HKLM\$hive" 2>$null | Out-Null
    $regExit = $LASTEXITCODE
    if ($regExit -eq 0) {
        $null = reg unload "HKLM\$hive" 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Log -msg "Unloaded registry hive: HKLM\$hive"
        } else {
            Write-Log -msg "WARNING: Failed to unload HKLM\$hive (exit $LASTEXITCODE)"
            $unloadFailed += $hive
        }
    } else {
        Write-Log -msg "Registry hive HKLM\$hive not loaded, skipping"
    }
}

foreach ($bhive in @('xCOMPONENTS','xDEFAULT','xNTUSER','xSOFTWARE','xSYSTEM')) {
    reg query "HKLM\$bhive" 2>$null | Out-Null
    $regExit = $LASTEXITCODE
    if ($regExit -eq 0) {
        $null = reg unload "HKLM\$bhive" 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Log -msg "Unloaded boot hive: HKLM\$bhive"
        } else {
            Write-Log -msg "WARNING: Failed to unload boot hive HKLM\$bhive (exit $LASTEXITCODE)"
            $unloadFailed += $bhive
        }
    } else {
        Write-Log -msg "Boot hive HKLM\$bhive not loaded, skipping"
    }
}

[GC]::Collect()
[GC]::WaitForPendingFinalizers()
Start-Sleep -Milliseconds 500

if ($unloadFailed.Count -gt 0) {
    Write-Host ("[WARN] Could not unload: $($unloadFailed -join ', ')") -ForegroundColor Yellow
    Write-Host "  This may cause file locks in the next phase. If DISM fails, reboot and resume." -ForegroundColor Yellow
} else {
    Write-Host ("[OK] Registry unloaded (install + boot WIM hives)") -ForegroundColor Green
}

Write-Host ("`n[INFO] Cleaning up image...") -ForegroundColor Cyan
Write-Host "  DISM component cleanup - may take 5-15 minutes. Press [S] to skip." -ForegroundColor DarkGray
Write-Log -msg "Cleaning up image"
if ($DoWinSxSCleanup -or $DoDefenderRemove -or $DoMicroMode) {
    Write-Host "  [INFO] WinSxS dirs were stripped - running component reconciliation (no /ResetBase)..." -ForegroundColor DarkGray
    Write-Log -msg "WinSxS dirs stripped - reconciling component database without /ResetBase"
    try {
        Invoke-DismWithTimeout -Description "Component reconciliation" -PowerShellCmd {dism /image:"$installMountDir" /Cleanup-Image /StartComponentCleanup} -DismCmd {dism /image:"$installMountDir" /Cleanup-Image /StartComponentCleanup} -TimeoutSeconds 900 -AllowSkip $true
        Write-Host "  [OK] Component database reconciled" -ForegroundColor Green
    }
    catch { Write-Log -msg "Component reconciliation failed (non-fatal): $_"; Write-ErrorLog -Message "Component reconciliation error: $_" -Level "WARN" -Source "DISM" }
} else {
    try { Invoke-DismWithTimeout -Description "Component cleanup" -PowerShellCmd {dism /image:"$installMountDir" /Cleanup-Image /StartComponentCleanup /ResetBase} -DismCmd {dism /image:"$installMountDir" /Cleanup-Image /StartComponentCleanup /ResetBase} -TimeoutSeconds 900 -AllowSkip $true }
    catch { Write-Log -msg "Component cleanup failed (non-fatal): $_"; Write-ErrorLog -Message "Component cleanup error: $_" -Level "WARN" -Source "DISM" }
}
Write-Progress -Activity "Image Cleanup" -Completed
Write-Log -msg "Deep image cleanup completed"
