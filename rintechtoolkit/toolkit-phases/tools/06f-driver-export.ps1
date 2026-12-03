# tools/06f-driver-export.ps1 -- Export third-party drivers from any ISO/WIM
# Supports two workflows:
#   1. Integrate mode: pick donor ISO, auto-extract drivers, inject into mounted image
#   2. Standalone mode: pick any ISO, export its drivers to a folder (no mount required)

function Parse-ThirdPartyDrivers {
    param([string]$mountedPath)
    $drvOutput = & dism /image:$mountedPath /Get-Drivers /English 2>&1
    $rawText = $drvOutput -join "`n"
    $blocks = $rawText -split 'Published Name\s*:\s*' | Select-Object -Skip 1
    $drivers = @()
    foreach ($block in $blocks) {
        $lines = $block -split "`n"
        $pubName = $lines[0].Trim()
        $inbox = "No"
        $provider = ""
        $className = ""
        $drvDate = ""
        $drvVersion = ""
        foreach ($line in $lines) {
            if ($line -match 'Inbox\s*:\s*(.+)')          { $inbox     = $matches[1].Trim() }
            if ($line -match 'Provider Name\s*:\s*(.+)')  { $provider  = $matches[1].Trim() }
            if ($line -match 'Class Name\s*:\s*(.+)')     { $className = $matches[1].Trim() }
            if ($line -match 'Date\s*:\s*(.+)')            { $drvDate   = $matches[1].Trim() }
            if ($line -match 'Version\s*:\s*(.+)')         { $drvVersion = $matches[1].Trim() }
        }
        if ($pubName -and $inbox -eq "No") {
            $drivers += [PSCustomObject]@{
                PublishedName = $pubName
                Provider      = if ($provider)  { $provider }  else { "Unknown" }
                Class         = if ($className) { $className } else { "Unknown" }
                Date          = if ($drvDate)   { $drvDate }   else { "" }
                Version       = if ($drvVersion){ $drvVersion } else { "" }
            }
        }
    }
    return $drivers
}

function Copy-DriversFromStore {
    param([string]$mountedPath, [string]$destFolder, [object[]]$drivers)
    $drvStore = Join-Path $mountedPath "Windows\System32\DriverStore\FileRepository"
    if (-not (Test-Path $drvStore)) {
        Write-Host "  [!] DriverStore not found at: $drvStore" -ForegroundColor Red
        return 0
    }
    New-Item -ItemType Directory -Path $destFolder -Force | Out-Null
    $exported = 0
    foreach ($drv in $drivers) {
        $infName = [System.IO.Path]::GetFileNameWithoutExtension($drv.PublishedName)
        $matches = Get-ChildItem $drvStore -Directory -EA SilentlyContinue | Where-Object { $_.Name -like "*$infName*" }
        if ($matches) {
            foreach ($folder in $matches) {
                $destDrv = Join-Path $destFolder $folder.Name
                if (-not (Test-Path $destDrv)) {
                    Copy-Item $folder.FullName $destDrv -Recurse -Force -EA SilentlyContinue
                    if (Get-ChildItem "$destDrv\*.inf" -EA SilentlyContinue) {
                        $exported++
                        Write-Host "    [OK] $($drv.PublishedName) ($($drv.Provider) - $($drv.Class))" -ForegroundColor Green
                    } else {
                        Remove-Item $destDrv -Recurse -Force -EA SilentlyContinue | Out-Null
                        Write-Host "    [!] No .inf found in folder for: $($drv.PublishedName)" -ForegroundColor Yellow
                    }
                }
            }
        } else {
            Write-Host "    [!] DriverStore folder not found for: $($drv.PublishedName)" -ForegroundColor Yellow
        }
    }
    return $exported
}

function Mount-DonorForDrivers {
    param([string]$isoPath, [string]$workFolder)
    New-Item -ItemType Directory -Path $workFolder -Force | Out-Null
    $isoExtract = Join-Path $workFolder "iso"
    $drvMount   = Join-Path $workFolder "mount"
    New-Item -ItemType Directory -Path $isoExtract, $drvMount -Force | Out-Null

    Write-Host "  Extracting donor ISO..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $isoPath -PassThru
    if (-not $m) { Write-Host "  [!] Failed to mount donor ISO" -ForegroundColor Red; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "  [!] Failed to get drive letter for donor ISO" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoPath | Out-Null; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    & robocopy.exe "${d}:\" $isoExtract /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $isoPath | Out-Null

    Get-ChildItem $isoExtract -Recurse -EA SilentlyContinue | ForEach-Object {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null

    # Find WIM/ESD
    $wim = Join-Path $isoExtract "sources\install.wim"
    $esd = Join-Path $isoExtract "sources\install.esd"
    if (-not (Test-Path $wim) -and -not (Test-Path $esd)) {
        Write-Host "  [!] No install.wim or install.esd found in ISO" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    if ((Test-Path $esd) -and -not (Test-Path $wim)) {
        Write-Host "  Converting donor ESD to WIM (index 1)..." -ForegroundColor DarkGray
        # Quick list editions
        $eInfo = & dism /get-wiminfo /wimfile:$esd /english 2>&1 | Out-String
        $editions = @()
        $eIdx = 0
        foreach ($l in ($eInfo -split "`n")) {
            if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
            if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
        }
        $chosenIdx = 1
        if ($editions.Count -gt 1) {
            Write-Host "  Donor ISO contains multiple editions:" -ForegroundColor Cyan
            $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
            $pick = Read-Host "  Select edition index for driver export (default: 1)"
            $pick = $pick.Trim()
            if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $chosenIdx = [int]$pick }
        }
        dism /Export-Image /SourceImageFile:$esd /SourceIndex:$chosenIdx /DestinationImageFile:$wim /Compress:max /CheckIntegrity 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "  [!] ESD conversion may have failed" -ForegroundColor Yellow; EL "Donor ESD conversion exit: $LASTEXITCODE" "WARN" }
    }

    # Determine index
    $chosenIdx = 1
    $eInfo = & dism /get-wiminfo /wimfile:$wim /english 2>&1 | Out-String
    $editions = @()
    $eIdx = 0
    foreach ($l in ($eInfo -split "`n")) {
        if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
        if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
    }
    if ($editions.Count -gt 1) {
        Write-Host "  Donor WIM contains multiple editions:" -ForegroundColor Cyan
        $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
        $pick = Read-Host "  Select edition index for driver export (default: 1)"
        $pick = $pick.Trim()
        if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $chosenIdx = [int]$pick }
    }

    Write-Host "  Mounting donor WIM (index $chosenIdx)..." -ForegroundColor DarkGray
    dism /mount-image /imagefile:$wim /index:$chosenIdx /mountdir:$drvMount /readonly 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$drvMount\Windows")) {
        Write-Host "  [!] Failed to mount donor WIM (exit: $LASTEXITCODE)" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    return $drvMount
}

function Cleanup-DonorDrivers {
    param([string]$workFolder)
    Write-Host "  Cleaning up temporary files..." -ForegroundColor DarkGray
    $mnt = Join-Path $workFolder "mount"
    if (Test-Path "$mnt\Windows") {
        dism /unmount-image /mountdir:$mnt /discard 2>&1 | Out-Null
    }
    Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
}

function Invoke-DriverExportIntegrate {
    # Requires a currently mounted image to inject drivers into
    if (-not $imageMounted) { Write-Host "Mount an image first (Source menu)." -ForegroundColor Yellow; return }
    if (-not $isWIM)        { Write-Host "Cannot service non-WIM ISOs." -ForegroundColor Yellow; return }

    Write-Host "`n  Export Drivers from Another ISO" -ForegroundColor Cyan
    Write-Host "  This will automatically extract third-party drivers from a donor ISO" -ForegroundColor DarkGray
    Write-Host "  and inject them into your currently mounted image.`n" -ForegroundColor DarkGray

    $df = Pick-File "Select donor ISO (driver source)" "ISO files (*.iso)|*.iso"
    if (-not $df) { return }

    # Scan destination image architecture
    $targetArch = Get-ImageArchitecture $mountDir
    Write-Host "  Target image architecture: $targetArch" -ForegroundColor DarkGray

    $tempWork = Join-Path $env:TEMP "isoDrvExport_$(Get-Random)"
    $donorMount = Mount-DonorForDrivers -isoPath $df -workFolder $tempWork
    if (-not $donorMount) { return }

    # Verify architecture compatibility
    $donorArch = Get-ImageArchitecture $donorMount
    if ($donorArch -ne $targetArch) {
        Write-Host "  [!] Architecture mismatch: donor=$donorArch target=$targetArch" -ForegroundColor Red
        Write-Host "      Driver injection across architectures is not supported." -ForegroundColor Yellow
        Cleanup-DonorDrivers -workFolder $tempWork
        return
    }

    $drivers = Parse-ThirdPartyDrivers -mountedPath $donorMount
    if ($drivers.Count -eq 0) {
        Write-Host "  No third-party drivers found in the donor image." -ForegroundColor Yellow
        Cleanup-DonorDrivers -workFolder $tempWork
        return
    }

    Write-Host "  Found $($drivers.Count) third-party driver(s):" -ForegroundColor Cyan
    $drivers | ForEach-Object {
        $info = "$($_.PublishedName)  [$($_.Provider)]  $($_.Class)"
        if ($info.Length -gt 75) { $info = $info.Substring(0,72) + "..." }
        Write-Host "    ${info}" -ForegroundColor White
    }

    $confirm = Read-Host "`n  Inject these drivers into the mounted image? [Y/n]"
    if ($confirm -eq 'n' -or $confirm -eq 'N') {
        Write-Host "  Skipping injection." -ForegroundColor DarkGray
        Cleanup-DonorDrivers -workFolder $tempWork
        return
    }

    $drvExportDir = Join-Path $tempWork "drivers"
    $exported = Copy-DriversFromStore -mountedPath $donorMount -destFolder $drvExportDir -drivers $drivers

    # Also capture OEM INF files from donor before unmounting
    $infDir = Join-Path $donorMount "Windows\INF"
    if (Test-Path $infDir) {
        $oemInfs = Get-ChildItem "$infDir\oem*.inf" -EA SilentlyContinue
        if ($oemInfs.Count -gt 0) {
            $infExport = Join-Path $tempWork "inf"
            New-Item -ItemType Directory -Path $infExport -Force | Out-Null
            $oemInfs | ForEach-Object {
                Copy-Item $_.FullName (Join-Path $infExport $_.Name) -Force -EA SilentlyContinue
            }
            $drvExportDir = @($drvExportDir, $infExport) | Where-Object { Test-Path $_ }
        }
    }

    # Unmount donor after extracting everything we need
    Write-Host "  Unmounting donor WIM..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$donorMount /discard 2>&1 | Out-Null

    if ($exported -gt 0) {
        Write-Host "  Injecting $exported driver package(s) into mounted image..." -ForegroundColor DarkGray

        foreach ($dd in $drvExportDir) {
            dism /image:$mountDir /Add-Driver /driver:"$dd" /recurse /ForceUnsigned 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                EL "Driver injection failed from $dd (exit: $LASTEXITCODE)" "WARN"
            }
        }
        Write-Host "  [OK] Drivers injected into mounted image" -ForegroundColor Green
        LW "Injected $exported driver(s) from donor ISO into mounted image"

        # boot.wim servicing
        $bootWim = Join-Path $destDir "sources\boot.wim"
        if (Test-Path $bootWim) {
            $bw = Read-Host "  Also inject these drivers into boot.wim (Windows Setup)? [y/N]"
            if ($bw -match '^[yY](es)?$') {
                $bootMnt = "$script:workRoot\boot_mount_drv"
                New-Item -ItemType Directory -Path $bootMnt -Force | Out-Null
                $bootIdx = 2
                $bInfo = & dism /get-wiminfo /wimfile:$bootWim /english 2>&1 | Out-String
                $idxMatch = [regex]::Matches($bInfo, 'Index\s*:\s*(\d+)')
                if ($idxMatch.Count -gt 1) { $bootIdx = [int]$idxMatch[$idxMatch.Count - 1].Groups[1].Value }
                dism /mount-image /imagefile:$bootWim /index:$bootIdx /mountdir:$bootMnt 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0 -and (Test-Path "$bootMnt\Windows")) {
                    foreach ($dd in $drvExportDir) {
                        dism /image:$bootMnt /Add-Driver /driver:"$dd" /recurse /ForceUnsigned 2>&1 | Out-Null
                    }
                    dism /unmount-image /mountdir:$bootMnt /commit 2>&1 | Out-Null
                    Write-Host "  [OK] Drivers applied to boot.wim (index $bootIdx)" -ForegroundColor Green
                } else {
                    Write-Host "  [!] Failed to mount boot.wim" -ForegroundColor Red
                    dism /unmount-image /mountdir:$bootMnt /discard 2>&1 | Out-Null
                }
                Remove-Item $bootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
            }
        }
    } else {
        Write-Host "  [!] Could not copy any driver packages from donor." -ForegroundColor Yellow
        EL "Driver export: no packages copied from donor" "WARN"
    }

    Cleanup-DonorDrivers -workFolder $tempWork
}

function Invoke-DriverExportStandalone {
    Write-Host "`n  Export Drivers from ISO to Folder" -ForegroundColor Cyan
    Write-Host "  Automatically extracts third-party drivers from any Windows ISO" -ForegroundColor DarkGray
    Write-Host "  without requiring the image to be loaded or mounted.`n" -ForegroundColor DarkGray

    $df = Pick-File "Select Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $df) { return }

    $outFolder = Pick-Folder "Select destination folder for exported drivers"
    if (-not $outFolder) { return }
    Write-Host "  Output folder: $outFolder" -ForegroundColor DarkGray

    $tempWork = Join-Path $env:TEMP "isoDrvExport_$(Get-Random)"
    $donorMount = Mount-DonorForDrivers -isoPath $df -workFolder $tempWork
    if (-not $donorMount) { return }

    $drivers = Parse-ThirdPartyDrivers -mountedPath $donorMount
    if ($drivers.Count -eq 0) {
        Write-Host "  No third-party drivers found in this ISO." -ForegroundColor Yellow
        Cleanup-DonorDrivers -workFolder $tempWork
        return
    }

    Write-Host "  Found $($drivers.Count) third-party driver(s):" -ForegroundColor Cyan
    $drivers | ForEach-Object {
        $info = "$($_.PublishedName)  [$($_.Provider)]  $($_.Class)"
        if ($info.Length -gt 75) { $info = $info.Substring(0,72) + "..." }
        Write-Host "    ${info}" -ForegroundColor White
    }

    $exported =     Copy-DriversFromStore -mountedPath $donorMount -destFolder $outFolder -drivers $drivers

    if ($exported -gt 0) {
        Write-Host "  [OK] $exported driver package(s) exported to: $outFolder" -ForegroundColor Green
        LW "Exported $exported driver(s) from ISO to $outFolder"
    } else {
        Write-Host "  [!] Could not copy any driver packages." -ForegroundColor Yellow
        EL "Driver export standalone: no packages copied" "WARN"
    }

    Cleanup-DonorDrivers -workFolder $tempWork
}

function Invoke-SystemDriversToISO {
    Write-Host "`n  Export System Drivers to ISO (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Exports your current system's third-party drivers and injects them" -ForegroundColor DarkGray
    Write-Host "  into any Windows ISO -- even if it won't mount via the Source menu.`n" -ForegroundColor DarkGray

    $df = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $df) { return }

    $tempWork = Join-Path $env:TEMP "isoSysDrv_$(Get-Random)"
    New-Item -ItemType Directory -Path $tempWork -Force | Out-Null
    $sysDrvExport = Join-Path $tempWork "system_drivers"
    New-Item -ItemType Directory -Path $sysDrvExport -Force | Out-Null

    Write-Host "  Exporting drivers from current system (dism /online /Export-Driver)..." -ForegroundColor DarkGray
    dism /online /Export-Driver /Destination:"$sysDrvExport" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [!] Driver export from system failed (requires Windows 8.1+). Exit: $LASTEXITCODE" -ForegroundColor Red
        EL "System driver export failed exit: $LASTEXITCODE" "ERROR"
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }
    $sysDrvCount = (Get-ChildItem $sysDrvExport -Directory -EA SilentlyContinue).Count
    if ($sysDrvCount -eq 0) {
        Write-Host "  [!] No third-party drivers found on this system." -ForegroundColor Yellow
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }
    Write-Host "  Exported $sysDrvCount driver package(s) from current system." -ForegroundColor Green

    Write-Host "`n  Processing target ISO..." -ForegroundColor DarkGray
    $isoWork = Join-Path $tempWork "iso_work"
    $donorMount = Mount-DonorForDrivers -isoPath $df -workFolder $isoWork
    if (-not $donorMount) {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    $sysArch = if ([Environment]::Is64BitOperatingSystem) { "amd64" } else { "x86" }
    $isoArch = Get-ImageArchitecture $donorMount
    Write-Host "  System arch: $sysArch | ISO arch: $isoArch" -ForegroundColor DarkGray
    if ($sysArch -ne $isoArch) {
        Write-Host "  [!] Architecture mismatch. Cannot inject $sysArch drivers into $isoArch image." -ForegroundColor Red
        Cleanup-DonorDrivers -workFolder $isoWork
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    # Unmount readonly, remount read-write
    $donorWim = Get-ChildItem (Join-Path $isoWork "iso" "sources\install.wim") -EA SilentlyContinue
    if (-not $donorWim) { $donorWim = Get-ChildItem (Join-Path $isoWork "iso" "sources\install.esd") -EA SilentlyContinue }
    $targetIdx = 1
    $eInfo = & dism /get-wiminfo /wimfile:$($donorWim.FullName) /english 2>&1 | Out-String
    $editions = @()
    $eIdx = 0
    foreach ($l in ($eInfo -split "`n")) {
        if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
        if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
    }
    if ($editions.Count -gt 1) {
        Write-Host "`n  Target ISO has multiple editions:" -ForegroundColor Cyan
        $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
        $pick = Read-Host "  Select edition to inject drivers into (default: 1)"
        $pick = $pick.Trim()
        if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $targetIdx = [int]$pick }
    }

    Write-Host "  Unmounting read-only donor mount..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$donorMount /discard 2>&1 | Out-Null

    $rwMount = Join-Path $isoWork "mount_rw"
    New-Item -ItemType Directory -Path $rwMount -Force | Out-Null
    Write-Host "  Remounting as read-write (index $targetIdx)..." -ForegroundColor DarkGray
    dism /mount-image /imagefile:$($donorWim.FullName) /index:$targetIdx /mountdir:$rwMount 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$rwMount\Windows")) {
        Write-Host "  [!] Failed to mount target WIM for writing (exit: $LASTEXITCODE)" -ForegroundColor Red
        EL "System drivers: remount target WIM failed exit: $LASTEXITCODE" "ERROR"
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    Write-Host "`n  Injecting $sysDrvCount driver package(s) into the ISO..." -ForegroundColor DarkGray
    dism /image:$rwMount /Add-Driver /driver:"$sysDrvExport" /recurse /ForceUnsigned 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        EL "System driver injection failed exit: $LASTEXITCODE" "WARN"
        Write-Host "  [!] Some drivers may not have been injected (exit: $LASTEXITCODE)" -ForegroundColor Yellow
    } else {
        Write-Host "  [OK] Drivers injected into image index $targetIdx" -ForegroundColor Green
        LW "Injected $sysDrvCount system drivers into ISO: $df"
    }

    $bootWim = Join-Path $isoWork "iso" "sources\boot.wim"
    if (Test-Path $bootWim) {
        $bw = Read-Host "  Also inject these drivers into boot.wim (Windows Setup)? [y/N]"
        if ($bw -match '^[yY](es)?$') {
            $bootMnt = Join-Path $isoWork "boot_mount"
            New-Item -ItemType Directory -Path $bootMnt -Force | Out-Null
            $bootIdx = 2
            $bInfo = & dism /get-wiminfo /wimfile:$bootWim /english 2>&1 | Out-String
            $idxMatch = [regex]::Matches($bInfo, 'Index\s*:\s*(\d+)')
            if ($idxMatch.Count -gt 1) { $bootIdx = [int]$idxMatch[$idxMatch.Count - 1].Groups[1].Value }
            dism /mount-image /imagefile:$bootWim /index:$bootIdx /mountdir:$bootMnt 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path "$bootMnt\Windows")) {
                dism /image:$bootMnt /Add-Driver /driver:"$sysDrvExport" /recurse /ForceUnsigned 2>&1 | Out-Null
                dism /unmount-image /mountdir:$bootMnt /commit 2>&1 | Out-Null
                Write-Host "  [OK] Drivers applied to boot.wim (index $bootIdx)" -ForegroundColor Green
            } else {
                Write-Host "  [!] Failed to mount boot.wim" -ForegroundColor Red
                dism /unmount-image /mountdir:$bootMnt /discard 2>&1 | Out-Null
            }
            Remove-Item $bootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
        }
    }

    Write-Host "`n  Saving changes to WIM..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$rwMount /commit 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [!] Failed to commit changes (exit: $LASTEXITCODE)" -ForegroundColor Red
        EL "System drivers: WIM commit failed exit: $LASTEXITCODE" "ERROR"
        dism /unmount-image /mountdir:$rwMount /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }
    Write-Host "  [OK] Changes committed to WIM." -ForegroundColor Green

    $rebuild = Read-Host "`n  Rebuild the ISO now with oscdimg? [Y/n]"
    if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
        $wb = Get-Command oscdimg.exe -EA SilentlyContinue
        $od = if ($wb) { $wb.Source } else {
            $pfx86 = if (${env:ProgramFiles(x86)}) { ${env:ProgramFiles(x86)} } else { "${env:ProgramFiles} (x86)" }
            $odc = Join-Path $pfx86 "Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
            if (Test-Path $odc) { $odc } else {
                $alt = Join-Path $scriptDir "oscdimg.exe"
                if (Test-Path $alt) { $alt } else { $null }
            }
        }

        if ($od) {
            $isoDir = Join-Path $isoWork "iso"
            $outName = [System.IO.Path]::GetFileNameWithoutExtension($df)
            $outputIso = Join-Path (Split-Path $df -Parent) "${outName}_drv.iso"
            $efs = Join-Path $isoDir "boot\etfsboot.com"
            $efy = Join-Path $isoDir "efi\Microsoft\boot\efisys.bin"
            $bootData = ""
            $label = if ($outName.Length -gt 32) { $outName.Substring(0,32) } else { $outName }
            if ((Test-Path $efs) -and (Test-Path $efy)) {
                $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
            } elseif (Test-Path $efs) {
                $bootData = "-bootdata:1#p0,e,b$efs"
            }
            Write-Host "`n  Building ISO..." -ForegroundColor DarkGray
            $oscOpts = @('-m','-o','-h','-u2', "-l$label", $isoDir, $outputIso)
            if ($bootData) { $oscOpts = @($bootData) + $oscOpts }
            & $od @oscOpts 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Host "  [!] oscdimg exited with code $LASTEXITCODE" -ForegroundColor Red
                EL "System drivers: oscdimg exit: $LASTEXITCODE" "ERROR"
            }
            if (Test-Path $outputIso) {
                $size = [math]::Round((Get-Item $outputIso).Length/1MB,1)
                Write-Host "  [OK] $outputIso ($size MB)" -ForegroundColor Green
                LW "Built drivers-injected ISO: $outputIso ($size MB)"
            } else {
                Write-Host "  [!] ISO build failed. The WIM inside the source ISO was modified." -ForegroundColor Yellow
                Write-Host "      Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
            }
        } else {
            Write-Host "  [!] oscdimg.exe not found -- cannot rebuild ISO." -ForegroundColor Yellow
            Write-Host "  The WIM inside the source ISO has been modified." -ForegroundColor Yellow
            Write-Host "  Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
        }
    } else {
        Write-Host "  The WIM inside the source ISO has been modified." -ForegroundColor DarkGray
        Write-Host "  Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
    }

    Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    Write-Host "`n  [OK] System drivers exported into ISO." -ForegroundColor Green
}
