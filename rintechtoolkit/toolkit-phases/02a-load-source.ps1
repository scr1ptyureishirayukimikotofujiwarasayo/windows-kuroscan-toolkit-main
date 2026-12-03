# =========================================== CORE FUNCTIONS ===========================================
function Load-Source {
    if (-not $isoFile) { $isoFile = Pick-File "Select Windows ISO" "ISO files (*.iso)|*.iso"; if (-not $isoFile) { return $false } }
    $script:isoFile = $isoFile
    # Backup (keep only the 2 most recent backup_*.iso files so ISOBackup does not fill the disk)
    $bd = Join-Path $toolkitRoot 'ISOBackup'; if (-not (Test-Path $bd)) { New-Item -ItemType Directory -Path $bd -Force | Out-Null }
    $backupTs = Get-Date -Format 'yyyyMMdd_HHmmss'
    $script:backupIso = Join-Path $bd "backup_${backupTs}.iso"
    try { Copy-Item $isoFile $backupIso -Force -ErrorAction Stop; LW "Backup: $backupIso" } catch { Write-Host "[!] Failed to backup ISO: $_" -ForegroundColor Red; EL "ISO backup failed: $_" "ERROR"; return $false }
    $oldBackups = @(Get-ChildItem $bd -Filter 'backup_*.iso' -File -EA SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 2)
    if ($oldBackups.Count -gt 0) {
        Write-Host "  [INFO] Keeping the 2 newest ISO backups; removing $($oldBackups.Count) older one(s)." -ForegroundColor DarkGray
        foreach ($ob in $oldBackups) {
            try { Remove-Item $ob.FullName -Force -ErrorAction Stop; LW "Pruned old backup: $($ob.Name)" }
            catch { Write-Host "  [!] Could not remove old backup $($ob.Name): $_" -ForegroundColor Yellow; EL "Failed to prune backup $($ob.Name): $_" "WARN" }
        }
    }
    # Extract
    $wd = $script:workRoot
    $script:destDir = "$wd\iso"; $script:mountDir = "$wd\mount"
    New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    New-Item -ItemType Directory -Path $mountDir -Force | Out-Null
    # Disk space check (ISO extraction typically needs 10-30 GB)
    if (-not (Test-HasFreeSpace $wd (12GB))) {
        Write-Host "[!] Not enough free disk space at $wd (need 12+ GB)." -ForegroundColor Red
        Write-Host "    You can specify a different work directory (e.g. on a larger drive)." -ForegroundColor Yellow
        $alt = Read-Host "  Enter alternate work directory path, or press Enter to cancel"
        $alt = $alt.Trim()
        if ($alt -and (Test-Path (Split-Path $alt -Parent) -EA SilentlyContinue)) {
            if (-not (Test-Path $alt)) { New-Item -ItemType Directory -Path $alt -Force | Out-Null }
            if (-not (Test-HasFreeSpace $alt (12GB))) {
                Write-Host "[!] Not enough space on that drive either. Aborting." -ForegroundColor Red
                return $false
            }
            $script:workRoot = $alt
            $wd = $alt
            $script:destDir = "$wd\iso"; $script:mountDir = "$wd\mount"
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            New-Item -ItemType Directory -Path $mountDir -Force | Out-Null
            Write-Host "  [OK] Work directory set to $wd" -ForegroundColor Green
        } else {
            return $false
        }
    }
    $script:markerFile = Join-Path $wd '.toolkit_marker'
    if (-not (Test-Path $script:markerFile)) { New-Item -ItemType File -Path $script:markerFile -Force | Out-Null }
    Write-Host "  Extracting ISO (this may take a few minutes)..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $isoFile -PassThru
    if (-not $m) { Write-Host "[!] Failed to mount ISO" -ForegroundColor Red; return $false }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "[!] Failed to get drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoFile | Out-Null; return $false }
    $frames = @('|','/','-','\'); $fi = 0
    $extractJob = Start-Job -ScriptBlock { param($src,$dst) & robocopy.exe $src $dst /E /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1 | Out-Null; $LASTEXITCODE } -ArgumentList "${d}:\", $destDir
    while ($extractJob.State -eq 'Running') {
        Write-Host "`r  $($frames[$fi % 4]) Extracting ISO..." -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 200; $fi++
    }
    Write-Host "`r                                   " -NoNewline
    $robocopyExit = Receive-Job $extractJob
    Remove-Job $extractJob -Force -EA SilentlyContinue
    if ($null -eq $robocopyExit) { $robocopyExit = 0 }
    if ($robocopyExit -ge 8) { Write-Host "`r[!] ISO extraction had errors (robocopy exit: $robocopyExit)" -ForegroundColor Yellow; EL "Robocopy failed during ISO extraction (exit: $robocopyExit)" "WARN"; Dismount-DiskImage -ImagePath $isoFile | Out-Null; return $false }
    Dismount-DiskImage -ImagePath $isoFile | Out-Null
    Get-ChildItem $destDir -Recurse -EA SilentlyContinue | % {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null
    # Check for WIM/ESD or XP-style ISO
    $script:wimPath = Join-Path $destDir "sources\install.wim"
    $ep = Join-Path $destDir "sources\install.esd"
    $xpCheck = Join-Path $destDir "i386\winnt32.exe"
    if ((Test-Path $xpCheck) -and -not (Test-Path $wimPath) -and -not (Test-Path $ep)) {
        $script:isWIM = $false; $script:sourceLoaded = $true; $script:imageMounted = $false
        $script:winVer = "5.1"; $script:build = 2600
        Write-Host "[!] XP/2003 ISO detected (i386-based, not WIM)." -ForegroundColor Yellow
        Write-Host "[!] DISM servicing is unavailable. You can still build the ISO." -ForegroundColor Yellow
        LW "Non-WIM ISO loaded (XP/2003-style)"
        return $true
    }
    if ((Test-Path $ep) -and -not (Test-Path $wimPath)) {
        Write-Host "ESD found. Listing editions..." -ForegroundColor Yellow
        $rawEInfo = & dism /get-wiminfo "/wimfile:$ep" /english 2>&1
        if ($LASTEXITCODE -ne 0) { Write-Host "[!] Failed to read ESD info (exit: $LASTEXITCODE)" -ForegroundColor Red; EL "DISM get-wiminfo on ESD failed exit: $LASTEXITCODE" "ERROR"; return $false }
        $eInfo = @($rawEInfo)
        $eEds = @()
        $eIdx = 0
        for ($i=0; $i -lt $eInfo.Count; $i++) {
            if ($eInfo[$i] -match "Index\s*:\s*(\d+)") { $eIdx = [int]$matches[1] }
            if ($eInfo[$i] -match "Name\s*:\s*(.+)" -and $eIdx) { $eEds += @{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
        }
        foreach ($e in $eEds) { Write-Host "  $($e.Index). $($e.Name)" }
        $esdIdx = 1
        if ($winEdition) {
            $matched = @($eEds | ? { $_.Name -ieq $winEdition })
            $esdIdx = if ($matched.Count -gt 0) { $matched[0].Index } else { 1 }
        } else {
            $cE = Read-Host "Select ESD index (default 1)"
            $tmp = 0
            if ([int]::TryParse($cE, [ref]$tmp)) { $esdIdx = $tmp }
        }
        Write-Host "Converting ESD index $esdIdx..." -ForegroundColor DarkGray
        & dism /Export-Image "/SourceImageFile:$ep" "/SourceIndex:$esdIdx" "/DestinationImageFile:$wimPath" /Compress:max /CheckIntegrity 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $wimPath)) {
            Write-Host "[!] ESD to WIM conversion failed (exit: $LASTEXITCODE)." -ForegroundColor Red
            Write-Host "    Keeping the original ESD untouched: $ep" -ForegroundColor Yellow
            EL "ESD conversion failed exit: $LASTEXITCODE - source ESD kept" "ERROR"
            return $false
        }
        Write-Host "  [OK] Converted ESD to install.wim" -ForegroundColor Green
        Remove-Item $ep -Force
    }
    # List editions
    $rawInfo = & dism /get-wiminfo "/wimfile:$wimPath" /english 2>&1
    $info = @($rawInfo)
    $eds = @()
    $idx = 0
    for ($i=0; $i -lt $info.Count; $i++) {
        if ($info[$i] -match "Index\s*:\s*(\d+)") { $idx = [int]$matches[1] }
        if ($info[$i] -match "Name\s*:\s*(.+)" -and $idx) { $eds += @{Index=$idx; Name=$matches[1].Trim()}; $idx = 0 }
    }
    if ($eds.Count -eq 0) {
        Write-Host "[!] Could not detect any editions. DISM output:" -ForegroundColor Red
        $rawInfo | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
        EL "Edition detection failed - no editions found in WIM" "ERROR"
        return $false
    }
    Write-Host "`nEditions found:" -ForegroundColor Green
    foreach ($e in $eds) { Write-Host "  $($e.Index). $($e.Name)" }
    if ($winEdition) {
        $matched = @($eds | ? { $_.Name -ieq $winEdition })
        $script:sourceIndex = if ($matched.Count -gt 0) { $matched[0].Index } else { 1 }
    } else {
        $c = Read-Host "Select index"
        $tmp = 0
        $script:sourceIndex = if ([int]::TryParse($c, [ref]$tmp)) { $tmp } else { 1 }
    }
    # Unmount any leftover mount - verify using DISM state, not filesystem.
    # NOTE: the correct DISM switch is /Get-MountedImageInfo. /get-mountedimages is
    # NOT a valid command (returns error 87), so detection here used to silently fail.
    $mountedImages = (& dism /Get-MountedImageInfo /English 2>&1 | Out-String)
    if ($mountedImages -match [regex]::Escape($mountDir)) {
        Write-Host "[INFO] Leftover mount detected. Discarding..." -ForegroundColor Yellow
        dism /unmount-image "/mountdir:$mountDir" /discard 2>&1 | Out-Null
        $tries = 0
        do {
            Start-Sleep 1; $tries++
            $mountedImages = (& dism /Get-MountedImageInfo /English 2>&1 | Out-String)
        } while (($mountedImages -match [regex]::Escape($mountDir)) -and $tries -lt 30)
        # If it is STILL mounted (commonly a 'Status : Invalid' orphaned mount that
        # refuses to discard), force-clear stale mountpoints. This is the canonical
        # fix for DISM error 0xC1420127 ("image already mounted").
        if ($mountedImages -match [regex]::Escape($mountDir)) {
            Write-Host "[INFO] Mount stuck (likely 'Invalid' state). Running 'dism /cleanup-mountpoints'..." -ForegroundColor Yellow
            dism /cleanup-mountpoints 2>&1 | Out-Null
            $mountedImages = (& dism /Get-MountedImageInfo /English 2>&1 | Out-String)
        }
        if ($mountedImages -match [regex]::Escape($mountDir)) {
            Write-Host "[!] Could not clear the leftover mount automatically." -ForegroundColor Red
            Write-Host "    Close any program using $mountDir, then reboot or run 'dism /cleanup-mountpoints'." -ForegroundColor Yellow
            EL "Leftover mount could not be cleared for $mountDir" "WARN"
        }
    }
    # Mount
    Write-Host "Mounting WIM image..." -ForegroundColor DarkGray
    dism /mount-image "/imagefile:$wimPath" "/index:$sourceIndex" "/mountdir:$mountDir" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        # Most common recoverable failure is a stale/orphaned mount (DISM 0xC1420127).
        # Discard + clear stale mountpoints, then retry the mount once.
        Write-Host "[INFO] Mount failed (exit: $LASTEXITCODE). Clearing stale mountpoints and retrying..." -ForegroundColor Yellow
        EL "WIM mount failed exit: $LASTEXITCODE - retrying after cleanup-mountpoints" "WARN"
        dism /unmount-image "/mountdir:$mountDir" /discard 2>&1 | Out-Null
        dism /cleanup-mountpoints 2>&1 | Out-Null
        dism /mount-image "/imagefile:$wimPath" "/index:$sourceIndex" "/mountdir:$mountDir" 2>&1 | Out-Null
    }
    if ($LASTEXITCODE -ne 0) { Write-Host "Mount failed! (exit: $LASTEXITCODE)" -ForegroundColor Red
        Write-Host "  Common causes: corrupted WIM, DISM not installed, antivirus blocking, or the edition index doesn't exist." -ForegroundColor Yellow
        Write-Host "  If this persists, reboot and run 'dism /cleanup-mountpoints' before retrying." -ForegroundColor Yellow
        EL "WIM mount failed exit: $LASTEXITCODE" "ERROR"; return $false }
    if (-not (Test-Path "$mountDir\Windows")) { Write-Host "Mount failed!" -ForegroundColor Red; return $false }
    # Detect version with fallback
    Write-Host "Detecting Windows version..." -ForegroundColor DarkGray
    $bs = (dism "/image:$mountDir" /Get-Intl /English 2>&1 | Out-String)
    $bm = [regex]::Match($bs, "Image Version\s*:\s*(\d+\.\d+)\.(\d+)\.\d+")
    if (-not $bm.Success) {
        $bs2 = (dism "/image:$mountDir" /Get-ImageInfo /English 2>&1 | Out-String)
        $bm = [regex]::Match($bs2, "Version\s*:\s*(\d+\.\d+)\.(\d+)\.\d+")
    }
    $script:winVer = if ($bm.Success) { $bm.Groups[1].Value } else { "0.0" }
    $script:build = if ($bm.Success) { [int]$bm.Groups[2].Value } else { 0 }
    if (-not $bm.Success) { Write-Host "[!] Could not detect Windows version -- some features may misbehave" -ForegroundColor Yellow; EL "Version detection failed (both /Get-Intl and /Get-ImageInfo)" "WARN" }
    $script:sourceLoaded = $true; $script:imageMounted = $true
    $vn = Get-WinName $winVer
    LW "Source loaded: Index $sourceIndex $vn Build $build"
    Write-Host "[OK] Source loaded. $vn Build $build" -ForegroundColor Green
    return $true
}
