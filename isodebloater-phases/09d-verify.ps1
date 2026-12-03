$isoVerified = $false
$isoExists = Test-Path -Path $ISOFile

if ($isoExists) {
    try {
        $verifyMntResult = Mount-DiskImage -ImagePath "$ISOFile" -PassThru
        $verifyDrive = $null
        for ($dr = 0; $dr -lt 10; $dr++) {
            $verifyDrive = ($verifyMntResult | Get-Volume).DriveLetter
            if ($verifyDrive) { break }
            Start-Sleep -Milliseconds 300
        }
        if (-not $verifyDrive) {
            Write-Warning "Unable to detect ISO drive letter - verification skipped"
            Dismount-DiskImage -ImagePath "$ISOFile" -ErrorAction SilentlyContinue | Out-Null
        } else {
            $isoMountPoint = "${verifyDrive}:"
            $reqFiles = @("sources\install.wim", "sources\boot.wim", "boot\bcd", "boot\boot.sdi", "boot\etfsboot.com", "bootmgr", "bootmgr.efi", "efi\microsoft\boot\efisys.bin")
            $missingFiles = $reqFiles | Where-Object { -not (Test-Path (Join-Path $isoMountPoint $_)) }

            # Validate WIM file sizes while the ISO is still mounted (must run before dismount)
            $wimPath = Join-Path $isoMountPoint "sources\install.wim"
            $wimOk = $true
            if (Test-Path $wimPath) {
                $wimSize = (Get-Item $wimPath).Length
                if ($wimSize -lt 10MB) {
                    Write-Host "`n[!] install.wim is suspiciously small (${wimSize} bytes) - likely corrupt or incomplete" -ForegroundColor Red
                    $wimOk = $false
                }
            } else {
                $wimOk = $false
            }

            Dismount-DiskImage -ImagePath "$ISOFile" 2>&1 | Write-Log

            if ($missingFiles -or (-not $wimOk)) {
                Write-Host "`nCreated ISO is MISSING critical files:" -ForegroundColor Red
                foreach ($mf in $missingFiles) { Write-Host "    - $mf" -ForegroundColor Red }
                Write-Log -msg "ISO verification FAILED - missing: $($missingFiles -join ', ')"
            } else {
                Write-Host "`nISO verification: all critical files present" -ForegroundColor Green
                Write-Log -msg "ISO verification successful"
                $isoVerified = $true
            }
            Write-Progress -Activity "Creating ISO" -Completed
        }
    }
    catch {
        Write-Warning "Unable to verify ISO integrity: $_"
        Write-Log -msg "ISO verification error: $_"
        try { Dismount-DiskImage -ImagePath "$ISOFile" -ErrorAction SilentlyContinue | Out-Null } catch {}
    }
} else {
    Write-Host "`nISO file was NOT created at: $ISOFile" -ForegroundColor Red
    Write-Log -msg "ISO file not found at: $ISOFile"
}

if ($isoExists) {
    if ($isoVerified) {
        Write-Host "`nScript Completed. ISO saved to: $ISOFile" -ForegroundColor Green
    } else {
        Write-Host "`nISO was created but verification found issues" -ForegroundColor Yellow
        Write-Host "  The ISO may still be usable. Check it manually." -ForegroundColor Yellow
    }
} else {
    Write-Host "`nNo ISO was produced. Review the error logs." -ForegroundColor Red
}

Write-ErrorSummary

Write-Log -msg "Removing temporary files"
try {
    Remove-TempFiles
}
catch {
    Write-Log -msg "Failed to remove temporary files: $_"
}
finally {
    Write-Log -msg "Script completed"
}

Write-Host
if (-not $noPrompt) { Pause }
