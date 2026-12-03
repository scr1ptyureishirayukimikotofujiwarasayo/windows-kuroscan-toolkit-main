# Check files availability
$installWimPath = Join-Path $destinationPath "sources\install.wim"
$installEsdPath = Join-Path $destinationPath "sources\install.esd"

# Handling install.wim and install.esd
if (-not (Test-Path $installWimPath)) {
    Write-Host "`ninstall.wim not found. Searching for install.esd..."
    if (Test-Path $installEsdPath) {
        Write-Host "`ninstall.esd found at " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        Write-Log -msg "install.esd found. Converting..."
        Write-Host "Details for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        try {
            # Get image info from install.esd
            $esdInfo = Get-ImageIndex -ImagePath $installEsdPath
            if (-not $esdInfo) {
                Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
                Remove-TempFiles
                Pause
                throw 'Phase aborted by user/error exit'
            }
            # Print image details from install.esd
            foreach ($image in $esdInfo) {
                Write-Host "$($image.Index). $($image.ImageName)"
            }
            # If winEdition is specified, find the index; else prompt user
            if ($winEdition) {
                $matchedImage = $esdInfo | Where-Object { $_.ImageName -ieq $winEdition }
                if ($matchedImage) { $sourceIndex = $matchedImage.Index }
                else { $sourceIndex = 1 }
            }
            elseif ($noPrompt) { Write-Error "ESD detected but no -winEdition specified with -noPrompt. Cannot select index."; Remove-TempFiles; throw 'Phase aborted (no prompt)' }
            else { $sourceIndex = Read-Host -Prompt "`nEnter the index to convert and mount" }
            if ($sourceIndex -notmatch '^\d+$') { Write-Warning "Invalid index; using 1"; $sourceIndex = 1 }
            if ([long]$sourceIndex -gt [int]::MaxValue) { Write-Warning "Index too large; using 1"; $sourceIndex = 1 }
            if (-not ($esdInfo | Where-Object { $_.Index -eq [int]$sourceIndex })) { Write-Warning "Index not found; using 1"; $sourceIndex = 1 }
            # Check if the index is valid, print selected "ImageIndex - ImageName" for ESD path, print selected "ImageIndex - ImageName"
            $selectedImage = $esdInfo | Where-Object { $_.Index -eq [int]$sourceIndex }
            if ($selectedImage) {
                Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
                Write-Log -msg "Converting and Mounting image: $sourceIndex. $($selectedImage.ImageName)"
            }

            # Convert ESD to WIM
            Write-Progress -Activity "Converting ESD to WIM" -Status "Export-Image (max compression)..." -PercentComplete 30
            Invoke-DismWithTimeout -Description "ESD -> WIM conversion" -PowerShellCmd {Export-WindowsImage -SourceImagePath $installEsdPath -SourceIndex $sourceIndex -DestinationImagePath $installWimPath -CompressionType Maximum -CheckIntegrity} -DismCmd {dism /Export-Image /SourceImageFile:"$installEsdPath" /SourceIndex:$sourceIndex /DestinationImageFile:"$installWimPath" /Compress:max /CheckIntegrity} -TimeoutSeconds 1800 -AllowSkip $false
            # Mount the converted WIM with SourceIndex 1
            Write-Progress -Activity "Mounting Image" -Status "Mounting converted WIM..." -PercentComplete 70
            Clear-MountPoint -MountDir $installMountDir
            # Re-create the empty mount directory (required by both Mount-WindowsImage and dism /mount-image)
            New-Item -ItemType Directory -Path $installMountDir -Force | Out-Null
            # Defensive mount: try PS cmdlet first, only fall back to DISM CLI if mount truly failed
            $mountOk = $false
            try {
                $global:LASTEXITCODE = 0
                Mount-WindowsImage -ImagePath $installWimPath -Index 1 -Path $installMountDir 2>&1 | Write-Log
                # Verify mount actually succeeded by checking for boot.wim existence
                if (Test-Path "$installMountDir\Windows" -PathType Container) {
                    $mountOk = $true
                } else {
                    Write-Log -msg "Mount-WindowsImage returned without creating expected directory structure"
                }
            } catch {
                Write-Log -msg "Mount-WindowsImage threw: $_"
            }
            if (-not $mountOk) {
                Write-Log -msg "Trying DISM CLI fallback for mount..."
                $global:LASTEXITCODE = 0
                dism /mount-image /imagefile:"$installWimPath" /index:1 /mountdir:"$installMountDir" 2>&1 | Write-Log
                if ($LASTEXITCODE -ne 0) {
                    throw "DISM mount failed with exit code $LASTEXITCODE"
                }
            }
            Write-Progress -Activity "Mounting Image" -Completed
            $sourceIndex = 1  # After conversion, the new WIM will have only one image
        }
        catch {
            Write-Host "Failed to convert or mount the ESD image: $_" -ForegroundColor Red
            Write-Log -msg "Failed to mount image: $_"
            Write-ErrorLog -Message "ESD conversion/mount failed: $_" -Level "ERROR" -Source "ESD"
            Pause
            throw 'Phase aborted by user/error exit'
        }
    }
    else {
        Write-Host "Neither install.wim nor install.esd found. Make sure to mount the correct ISO" -ForegroundColor Red
        Write-Log -msg "Neither install.wim nor install.esd found"
        Pause
        throw 'Phase aborted by user/error exit'
    }
}
else {
    Write-Host "`nDetails for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installWimPath"
    Write-Log -msg "Getting image info"
    try {
        # Get image info from install.wim
        $wimInfo = Get-ImageIndex -ImagePath $installWimPath
        if (-not $wimInfo) {
            Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
            Remove-TempFiles
            Pause
            throw 'Phase aborted by user/error exit'
        }
        # Print image details from install.wim
        foreach ($image in $wimInfo) {
            Write-Host "$($image.Index). $($image.ImageName)"
        }
        # If winEdition is specified, find the index; else prompt user
        if ($winEdition) {
            $matchedImage = $wimInfo | Where-Object { $_.ImageName -ieq $winEdition }
            if ($matchedImage) { $sourceIndex = $matchedImage.Index }
            else { $sourceIndex = 1 }
        }
        elseif ($noPrompt) { Write-Error "Multiple images found but no -winEdition specified with -noPrompt. Cannot select index."; Remove-TempFiles; throw 'Phase aborted (no prompt)' }
        else { $sourceIndex = Read-Host -Prompt "`nEnter the index to mount" }
        if ($sourceIndex -notmatch '^\d+$') { Write-Warning "Invalid index; using 1"; $sourceIndex = 1 }
        if ([long]$sourceIndex -gt [int]::MaxValue) { Write-Warning "Index too large; using 1"; $sourceIndex = 1 }
        if (-not ($wimInfo | Where-Object { $_.Index -eq [int]$sourceIndex })) { Write-Warning "Index not found; using 1"; $sourceIndex = 1 }
        # Check if the index is valid, print selected "ImageIndex - ImageName" for WIM path, print selected "ImageIndex - ImageName"
        $selectedImage = $wimInfo | Where-Object { $_.Index -eq [int]$sourceIndex }
        if ($selectedImage) {
            Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
            Write-Log -msg "Mounting image: $sourceIndex. $($selectedImage.ImageName)"
        }

        # Ensure mount directory is fully clean (dismount ghost mounts + remove folder)
        Clear-MountPoint -MountDir $installMountDir
        # Re-create the empty mount directory (required by both Mount-WindowsImage and dism /mount-image)
        New-Item -ItemType Directory -Path $installMountDir -Force | Out-Null

        Write-Progress -Activity "Mounting Image" -Status "Mounting install.wim index $sourceIndex..." -PercentComplete 50
        # Defensive mount: try PS cmdlet first, only fall back to DISM CLI if mount truly failed
        $mountOk = $false
        try {
            $global:LASTEXITCODE = 0
            Mount-WindowsImage -ImagePath $installWimPath -Index $sourceIndex -Path $installMountDir 2>&1 | Write-Log
            # Verify mount actually succeeded by checking for boot.wim existence
            if (Test-Path "$installMountDir\Windows" -PathType Container) {
                $mountOk = $true
            } else {
                Write-Log -msg "Mount-WindowsImage returned without creating expected directory structure"
            }
        } catch {
            Write-Log -msg "Mount-WindowsImage threw: $_"
        }
        if (-not $mountOk) {
            Write-Log -msg "Trying DISM CLI fallback for mount..."
            $global:LASTEXITCODE = 0
            dism /mount-image /imagefile:"$installWimPath" /index:$sourceIndex /mountdir:"$installMountDir" 2>&1 | Write-Log
            if ($LASTEXITCODE -ne 0) {
                throw "DISM mount failed with exit code $LASTEXITCODE"
            }
        }
        Write-Progress -Activity "Mounting Image" -Completed
    }
    catch {
        Write-Host "Failed to mount the image: $_" -ForegroundColor Red
        Write-Log -msg "Failed to mount image: $_"
        Write-ErrorLog -Message "Failed to mount WIM image: $_" -Level "ERROR" -Source "Mount"
        Pause
        throw 'Phase aborted by user/error exit'
    }
}

# Verify mounted image is accessible via DISM (not just directory exists)
# A stale leftover mount passes Test-Path but fails all DISM operations.
Write-Host "Verifying mounted image..." -ForegroundColor DarkGray
$mountVerified = $false
$mountCheck = ""
for ($v = 0; $v -lt 3; $v++) {
    $mountCheck = & dism.exe /Image:"$installMountDir" /Get-CurrentEdition /English 2>&1 | Out-String
    if ($mountCheck -match 'Current Edition') {
        $mountVerified = $true
        break
    }
    Write-Log -msg "Mount verification attempt $($v+1) did not return 'Current Edition'. Waiting 5s..."
    Start-Sleep -Seconds 5
}
if (-not $mountVerified) {
    Write-Host ("[!] Mount verification FAILED - DISM cannot access the image.") -ForegroundColor Red
    Write-Host "    Stale leftover mount detected. Running automatic cleanup..." -ForegroundColor Yellow
    Write-Log -msg "Mount verification FAILED: $($mountCheck.Trim() -replace '\s+',' ')"
    Write-ErrorLog -Message "Mounted image exists but DISM cannot access it - auto-cleanup triggered" -Level "WARN" -Source "Mount"

    # Unload any toolkit registry hives (loaded hives lock mount files)
    Write-Host "    Unloading registry hives..." -ForegroundColor DarkGray
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    $tkHives = @('zCOMPONENTS','zDEFAULT','zNTUSER','zSOFTWARE','zSYSTEM','zCBS_SOFTWARE',
                 'xDEFAULT','xNTUSER','xSOFTWARE','xSYSTEM')
    foreach ($hn in $tkHives) {
        reg query "HKLM\$hn" 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { reg unload "HKLM\$hn" 2>&1 | Out-Null }
    }

    # Kill processes that may hold file handles on the mount dir
    Write-Host "    Stopping DISM processes..." -ForegroundColor DarkGray
    Get-Process -Name dism -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    # Dismount any registered ghost mounts first
    $allMounted = Get-WindowsImage -Mounted -ErrorAction SilentlyContinue
    if ($allMounted) {
        foreach ($img in $allMounted) {
            try { Dismount-WindowsImage -Path $img.Path -Discard -ErrorAction Stop | Out-Null } catch {}
            $global:LASTEXITCODE = 0
            & dism.exe /unmount-image /mountdir:"$($img.Path)" /discard 2>&1 | Out-Null
        }
        Start-Sleep -Seconds 2
    }

    # Discard the broken mount (retry)
    for ($dc = 0; $dc -lt 3; $dc++) {
        & dism.exe /unmount-image /mountdir:"$installMountDir" /discard 2>&1 | Out-Null
        Start-Sleep -Seconds 2
    }

    # Run DISM cleanup
    Write-Host "    Running dism /cleanup-wim and /cleanup-mountpoints..." -ForegroundColor DarkGray
    & dism.exe /cleanup-wim 2>&1 | Out-Null
    & dism.exe /cleanup-mountpoints 2>&1 | Out-Null
    Start-Sleep -Seconds 3

    # Delete mount directories
    Write-Host "    Removing WIDTemp mount directory..." -ForegroundColor DarkGray
    $mountDirParent = Split-Path $installMountDir -Parent
    Remove-Item -Path $mountDirParent -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
    Remove-Item -Path $installMountDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
    Remove-Item -Path $destinationPath -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
    Remove-Item -Path "$env:SystemDrive\WIDTemp" -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 2

    # Restart Explorer
    Start-Process explorer.exe -ErrorAction SilentlyContinue

    Write-Host ("`n  [CLEANUP COMPLETE] Stale mounts and work files have been removed.") -ForegroundColor Green
    Write-Host "  Please re-run the debloater now. The previous run's leftovers are gone." -ForegroundColor Yellow
    Write-Log -msg "Auto-cleanup completed. User should re-run the script."
    Pause
    throw 'Phase aborted by user/error exit'
}
Write-Host "  [OK] Mount verified" -ForegroundColor Green
Write-Log -msg "Mount verified successfully"
if ($installEsdPath -and (Test-Path $installEsdPath)) {
    Remove-Item $installEsdPath -Force
    Write-Log -msg "Original ESD file removed after successful conversion+verification"
}
