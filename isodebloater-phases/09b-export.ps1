Write-Host ("`n[INFO] Unmounting and Exporting image...") -ForegroundColor Cyan
Write-Log -msg "Unmounting image"

if (-not (Test-Path variable:installWimPath)) {
    $installWimPath = Join-Path $destinationPath "sources\install.wim"
}

[GC]::Collect()
[GC]::WaitForPendingFinalizers()
Start-Sleep -Milliseconds 500

$unmountSuccess = $false
$unmountAttempts = 0
$maxUnmountAttempts = 3

while (-not $unmountSuccess -and $unmountAttempts -lt $maxUnmountAttempts) {
    $unmountAttempts++
    try {
        Write-Progress -Activity "Saving Image" -Status "Unmounting image (committing changes)... Attempt $unmountAttempts/$maxUnmountAttempts" -PercentComplete 30
        $unmountResult = Invoke-DismWithTimeout -Description "Unmount and commit image" -PowerShellCmd {Dismount-WindowsImage -Path $installMountDir -Save} -DismCmd {dism /unmount-image /mountdir:"$installMountDir" /commit} -TimeoutSeconds 600 -AllowSkip $false
        if (-not $unmountResult) { throw "Unmount returned failure" }
        Write-Log -msg "Image unmounted successfully"
        $unmountSuccess = $true
    }
    catch {
        $errorMsg = $_.ToString()
        Write-Log -msg "Unmount attempt $unmountAttempts failed: $errorMsg"

        if ($errorMsg -match "Error 32|file.*used|another process") {
            if ($unmountAttempts -lt $maxUnmountAttempts) {
                Write-Host "  [RETRY] File lock detected. Clearing handles and retrying in 3 seconds..." -ForegroundColor Yellow
                [GC]::Collect()
                [GC]::WaitForPendingFinalizers()
                Start-Sleep -Seconds 3
                try { Get-ChildItem -Path "HKLM:\" -ErrorAction SilentlyContinue | Out-Null; [GC]::Collect() } catch {}
                continue
            }
        }

        Write-Host "`n`nFailed to Unmount the Image. Check Logs for more info." -ForegroundColor Red
        Write-ErrorLog -Message "Failed to unmount image after $unmountAttempts attempts: $_" -Level "ERROR" -Source "Unmount"
        Write-Host "Close all the Folders opened in the mountdir to complete the Script."
        # Do NOT call Remove-TempFiles here: the image may still be mounted, and force-deleting
        # the mount dir would leave a broken/orphaned WIM mount. Try to discard, then let the
        # user clean up manually.
        Write-Host "Attempting to discard the mounted image..." -ForegroundColor Yellow
        try { Dismount-WindowsImage -Path $installMountDir -Discard -ErrorAction Stop | Out-Null } catch {
            Write-Log -msg "Discard dismount failed: $_"
        }
        Write-Host "Run the following code in Powershell(as admin) to unmount the broken image: "
        Write-Host "Dismount-WindowsImage -Path $installMountDir -Discard" -ForegroundColor Yellow
        Write-Host "If the mount is still stuck, run: dism /Cleanup-Wim" -ForegroundColor Yellow
        Write-Log -msg "Failed to unmount image after $unmountAttempts attempts: $_"
        Write-Host "Temporary files were NOT deleted because the image may still be mounted." -ForegroundColor Yellow
        Write-ErrorSummary
        if (-not $noPrompt) { Pause }
        throw 'Phase aborted by user/error exit'
    }
}

Write-Log -msg "Exporting image"
$tempWimPath = "$destinationPath\sources\install_temp.wim"
$exportSuccess = $false

if ($DoESDConvert) {
    Write-Host ("`n[INFO] Compressing image to esd...") -ForegroundColor Cyan
    Write-Host "  This may take 15-45 minutes depending on ISO size" -ForegroundColor DarkGray
    Write-Log -msg "Compressing image to esd"
    Write-Progress -Activity "Exporting Image" -Status "Compressing to ESD (recovery compression)..." -PercentComplete 50
    try {
        Invoke-DismWithTimeout -Description "ESD compress and export" -PowerShellCmd {Export-WindowsImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Recovery} -DismCmd {dism /Export-Image /SourceImageFile:"$destinationPath\sources\install.wim" /SourceIndex:$sourceIndex /DestinationImageFile:"$tempWimPath" /Compress:Recovery} -TimeoutSeconds 3600
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Host "Compression completed" -ForegroundColor Green
            Write-Log -msg "Compression completed"
        } else {
            Write-Host "Compression failed - output not found" -ForegroundColor Red
            Write-Log -msg "Compression failed - output not found"
        }
    } catch {
        Write-Host "Compression failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Compression failed with error: $_"
    }
}
else {
    Write-Host ("`n[INFO] Exporting image to wim...") -ForegroundColor Cyan
    Write-Host "  This may take 10-20 minutes" -ForegroundColor DarkGray
    Write-Log -msg "Exporting image to wim"
    Write-Progress -Activity "Exporting Image" -Status "Exporting to WIM (max compression)..." -PercentComplete 50
    try {
        Invoke-DismWithTimeout -Description "WIM export" -PowerShellCmd {Export-WindowsImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Maximum} -DismCmd {dism /Export-Image /SourceImageFile:"$destinationPath\sources\install.wim" /SourceIndex:$sourceIndex /DestinationImageFile:"$tempWimPath" /compress:max} -TimeoutSeconds 1800 -AllowSkip $false
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Host "Export completed successfully" -ForegroundColor Green
            Write-Log -msg "Export completed successfully"
        } else {
            Write-Host "  First export produced no output, retrying with DISM CLI..." -ForegroundColor Yellow
            Write-Log -msg "Export retry: DISM CLI fallback without CheckIntegrity"
            $global:LASTEXITCODE = 0
            & dism /Export-Image /SourceImageFile:"$destinationPath\sources\install.wim" /SourceIndex:$sourceIndex /DestinationImageFile:"$tempWimPath" /compress:max 2>&1 | Write-Log
            if ($LASTEXITCODE -eq 0 -and (Test-Path $tempWimPath)) {
                $exportSuccess = $true
                Write-Host "Export completed via DISM CLI fallback" -ForegroundColor Green
                Write-Log -msg "Export completed via DISM CLI fallback"
            } else {
                Write-Host "Export failed - temp WIM not found after retry (exit $LASTEXITCODE)" -ForegroundColor Red
                Write-Log -msg "Export failed - temp WIM not found after retry (exit $LASTEXITCODE)"
            }
        }
    } catch {
        Write-Host "Export failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Export failed with error: $_"
    }
}
Write-Progress -Activity "Exporting Image" -Completed

if ($exportSuccess) {
    Write-Log -msg "Validating exported WIM before replacement..."
    $wimValid = $false
    try {
        $wimCheck = Get-WindowsImage -ImagePath $tempWimPath -ErrorAction Stop
        if ($wimCheck) { $wimValid = $true; Write-Log -msg "WIM validation passed: $($wimCheck.Count) images" }
    } catch {
        Write-Log -msg "WIM validation failed: $_"
    }

    if ($wimValid) {
        try {
            $backupWim = "$destinationPath\sources\install.wim.bak"
            Remove-Item $backupWim -Force -ErrorAction SilentlyContinue
            [GC]::Collect(); [GC]::WaitForPendingFinalizers(); Start-Sleep -Milliseconds 500
            Move-Item -Path $installWimPath -Destination $backupWim -Force -ErrorAction Stop
            Write-Log -msg "Original WIM backed up to $backupWim"
            Move-Item -Path $tempWimPath -Destination $installWimPath -Force -ErrorAction Stop
            Write-Log -msg "Exported WIM replaced successfully"
            # Use 200 MB as minimum threshold -- Ultra/Micro ISOs can be well under 1 GB
            if ((Get-Item $installWimPath).Length -gt 200MB) {
                Remove-Item -Path $backupWim -Force -ErrorAction SilentlyContinue
                Write-Log -msg "Backup deleted - new WIM validated by size"
            } else {
                Write-Log -msg "WARNING: New WIM suspiciously small (<200 MB) - keeping backup"
                Write-Host "New WIM looks too small (<200 MB). Backup kept at: $backupWim" -ForegroundColor Yellow
                Move-Item -Path $backupWim -Destination $installWimPath -Force -ErrorAction SilentlyContinue
                $exportSuccess = $false
            }
        } catch {
            Write-Log -msg "WIM replacement failed: $_ - attempting rollback"
            Write-ErrorLog -Message "WIM replacement failed: $_ - rolling back" -Level "ERROR" -Source "Export"
            if (Test-Path $backupWim) {
                try {
                    Move-Item -Path $backupWim -Destination $installWimPath -Force -ErrorAction Stop
                    Write-Log -msg "Rollback successful: original WIM restored from backup"
                } catch {
                    Write-Log -msg "CRITICAL: Rollback failed - original WIM may be lost: $_"
                    Write-ErrorLog -Message "CRITICAL: Rollback failed - original WIM at $backupWim could not be restored: $_" -Level "ERROR" -Source "Export"
                }
            } else {
                Write-Log -msg "CRITICAL: Rollback not possible - backup WIM not found at $backupWim"
                Write-ErrorLog -Message "CRITICAL: No backup WIM to roll back to" -Level "ERROR" -Source "Export"
            }
            $exportSuccess = $false
        }
    } else {
        $exportSuccess = $false
    }
}

if ($exportSuccess) {
    if (-not (Test-Path $installWimPath)) {
        Write-Host "Error: Unable to create the WIM file. Check logs for details." -ForegroundColor Red
        Write-Log -msg "Final install.wim missing"
        if (-not $noPrompt) { Pause }
        throw 'Phase aborted by user/error exit'
    } else {
        Write-Log -msg "WIM file successfully replaced"
    }
} else {
    Write-Host "Error: Unable to export modified WIM file. Check logs for details." -ForegroundColor Red
    Write-Log -msg "WIM export failed, original WIM file preserved"
    Write-ErrorLog -Message "WIM export failed, original WIM preserved" -Level "ERROR" -Source "Export"
    if (-not $noPrompt) { Pause }
    throw 'Phase aborted by user/error exit'
}

try {
    $wimPath = Get-WindowsImage -ImagePath $installWimPath -ErrorAction Stop
    if ($wimPath) {
        Write-Host "WIM file validation successful: $($wimPath.Count) images found" -ForegroundColor Green
        Write-Log -msg "WIM validation passed: $($wimPath.Count) images found"
        try { $fs = [System.IO.File]::Open($installWimPath, 'Open', 'Read'); $fs.Close() } catch {}
        Start-Sleep -Seconds 3
    } else {
        Write-Warning "WIM file validation returned no images"
        Write-Log -msg "WIM validation warning: No images returned"
    }
} catch {
    Write-Host "Error: WIM file validation failed - $($_)" -ForegroundColor Red
    Write-Log -msg "WIM validation failed: $_"
    Write-ErrorLog -Message "WIM validation failed after export: $_" -Level "ERROR" -Source "Export"
    Write-Host "  ISO build will likely fail. Check logs for details." -ForegroundColor Yellow
}
