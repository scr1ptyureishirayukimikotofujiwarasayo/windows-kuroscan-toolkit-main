# Create backup of original ISO for repair purposes
$isoBackupDir = Join-Path -Path $scriptDirectory -ChildPath 'ISOBackup'
$isoBackupPath = Join-Path -Path $isoBackupDir -ChildPath 'original_backup.iso'
if (-not (Test-Path $isoBackupDir)) { New-Item -ItemType Directory -Path $isoBackupDir -Force | Out-Null }

# Check available disk space before copying (need ~1.5x ISO size)
try {
    $isoSizeBytes = (Get-Item $isoFilePath).Length
    $drive = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue
    if ($drive -and $drive.Free -lt ($isoSizeBytes * 1.5)) {
        Write-Warning "Low disk space: need ~$([math]::Round($isoSizeBytes*1.5/1GB,1)) GB but only $([math]::Round($drive.Free/1GB,1)) GB free"
    }
} catch {}

if (-not (Test-Path $isoBackupPath) -or ((Test-Path $isoBackupPath) -and ((Get-Item $isoFilePath).LastWriteTime -ne (Get-Item $isoBackupPath).LastWriteTime -or (Get-Item $isoFilePath).Length -ne (Get-Item $isoBackupPath).Length))) {
    Write-Host "Backing up ISO to $isoBackupDir ..." -ForegroundColor DarkGray
    try {
        Copy-Item -Path $isoFilePath -Destination $isoBackupPath -Force
        Write-Log -msg "ISO backed up to $isoBackupPath"
    } catch {
        Write-Log -msg "Warning: Could not backup ISO: $_"
        $isoBackupPath = $null
    }
} else {
    Write-Log -msg "ISO backup already exists, skipping"
}

# Mounting ISO File
$mountResult = Mount-DiskImage -ImagePath "$isoFilePath" -PassThru
if (-not $mountResult) {
    Write-Host "Failed to mount the ISO file." -ForegroundColor Red
    Write-Log -msg "Failed to mount the ISO file."
    Pause
    throw 'Phase aborted by user/error exit'
}
# Retry drive-letter detection -- Get-Volume can race on slower systems
$sourceDriveLetter = $null
for ($dlr = 0; $dlr -lt 10; $dlr++) {
    $sourceDriveLetter = ($mountResult | Get-Volume | Select-Object -First 1).DriveLetter
    if ($sourceDriveLetter) { break }
    Start-Sleep -Milliseconds 300
}
if (-not $sourceDriveLetter) {
    Write-Host "Failed to detect drive letter for mounted ISO." -ForegroundColor Red
    Write-Log -msg "Drive letter detection failed after retries"
    Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction SilentlyContinue | Out-Null
    Pause
    throw 'Phase aborted by user/error exit'
}
Write-Log -msg "Mounted ISO file to drive: $sourceDriveLetter`:"

$sourceDrive = "${sourceDriveLetter}:\"                             # Source Drive of ISO
$destinationPath = "$env:SystemDrive\WIDTemp\winlite"               # Destination Path
$installMountDir = "$env:SystemDrive\WIDTemp\mountdir\installWIM"   # Mount Directory

# Clean up any leftover mounts from previous failed runs
# This MUST run before copying -- stale mounts block new mounts entirely.
Write-Host "Checking for leftover mounts..." -ForegroundColor Yellow
Write-Log -msg "Checking for leftover mounts"

# Unload all toolkit registry hives before cleanup.
# Loaded hives lock mount files (NTUSER.DAT/SOFTWARE/SYSTEM) via kernel handles.
# If a previous run crashed, these hives stay loaded and block /discard + Remove-Item.
[GC]::Collect()
[GC]::WaitForPendingFinalizers()
$tkHives = @('zCOMPONENTS','zDEFAULT','zNTUSER','zSOFTWARE','zSYSTEM','zCBS_SOFTWARE',
             'xDEFAULT','xNTUSER','xSOFTWARE','xSYSTEM')
foreach ($hn in $tkHives) {
    $prevEAP = $ErrorActionPreference; $ErrorActionPreference = 'SilentlyContinue'
    $null = reg query "HKLM\$hn" 2>$null
    $ErrorActionPreference = $prevEAP
    if ($LASTEXITCODE -eq 0) { reg unload "HKLM\$hn" 2>&1 | Out-Null }
}

# Note: We intentionally do NOT kill all DISM processes here to avoid interfering with 
# other running tools. Ghost mounts are cleaned up via Dismount-WindowsImage and 
# dism /cleanup-mountpoints below.
Start-Sleep -Seconds 1

# Dismount ANY registered mounts (even if directory was deleted -- ghost mounts)
$allMounted = Get-WindowsImage -Mounted -ErrorAction SilentlyContinue
if ($allMounted) {
    foreach ($img in $allMounted) {
        Write-Log -msg "Dismounting leftover image at $($img.Path)"
        try { Dismount-WindowsImage -Path $img.Path -Discard -ErrorAction Stop | Out-Null } catch {}
        $global:LASTEXITCODE = 0
        & dism.exe /unmount-image /mountdir:"$($img.Path)" /discard 2>&1 | Out-Null
    }
    Start-Sleep -Seconds 2
}

# Also target our specific paths directly
$global:LASTEXITCODE = 0
& dism.exe /unmount-image /mountdir:"$installMountDir" /discard 2>&1 | Out-Null
& dism.exe /unmount-image /mountdir:"$env:SystemDrive\WIDTemp\mountdir\bootWIM" /discard 2>&1 | Out-Null

& dism.exe /cleanup-wim 2>&1 | Out-Null
& dism.exe /cleanup-mountpoints 2>&1 | Out-Null
Start-Sleep -Seconds 3

$mountDirParent = Split-Path $installMountDir -Parent
if (Test-Path "$mountDirParent") {
    Write-Host "Removing leftover mount directory..." -ForegroundColor Yellow
    Remove-Item -Path "$env:SystemDrive\WIDTemp" -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 2
}

Write-Log -msg "Aggressive leftover cleanup completed"

# Copy Files
Write-Host "`nCopying files from " -NoNewline; Write-Host "`"$sourceDrive`"" -ForegroundColor Yellow -NoNewline; Write-Host " to " -NoNewline; Write-Host "`"$destinationPath`"" -ForegroundColor Yellow; Write-Log -msg "Copying files from $sourceDrive to $destinationPath"
try {
    if (-not (Test-Path $destinationPath)) { New-Item -ItemType Directory -Path $destinationPath -Force -ErrorAction Stop | Out-Null }
    Write-Log -msg "Starting file copy operation..."

    # Using Robocopy to copy files (multi-threaded for speed)
    $robocopyOutput = & robocopy.exe $sourceDrive $destinationPath /E /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    $robocopyExitCode = $LASTEXITCODE
    $robocopyOutput | ForEach-Object { Write-Log -msg $_ }
    # Robocopy exit codes 0-7 are success; 8+ indicate errors
    # Exit 0 means no files were copied (identical or source empty) — check that destination has content
    if ($robocopyExitCode -le 7) {
        # Verify at least some files were copied (not an empty/identical copy)
        $destFiles = Get-ChildItem -Path $destinationPath -Recurse -File -ErrorAction SilentlyContinue
        if ($destFiles.Count -eq 0) {
            throw "Robocopy reported success but destination is empty (exit: $robocopyExitCode)"
        }
        Write-Host "Copy completed successfully." -ForegroundColor Green
        Write-Log -msg "Copy completed (Exit: $robocopyExitCode, files: $($destFiles.Count))"
        Write-Log -msg "Removing read-only attributes..."
        Get-ChildItem -Path $destinationPath -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            try { $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) } catch {}
        } | Out-Null
    }
    else { throw "Robocopy failed: $robocopyExitCode" }
} catch { Write-Log -msg "Copy failed: $($_.Exception.Message)"; throw }

try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null}
catch {
    Write-Log -msg "Dismount failed: $($_.Exception.Message)"
    Write-Host "  [WARNING] Could not dismount source ISO - it may still be mounted in Explorer" -ForegroundColor Yellow
    Write-Host "  You can manually eject it later via File Explorer" -ForegroundColor Yellow
}
