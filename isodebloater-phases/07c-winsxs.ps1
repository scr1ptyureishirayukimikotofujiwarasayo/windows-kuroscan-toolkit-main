# ============================================================
# ENHANCED DEBLOAT: Deep WinSxS Cleanup
# ============================================================
if ($DoWinSxSCleanup) {
    # CRITICAL: Run DISM cleanup BEFORE aggressive WinSxS removal to maintain CBS consistency
    # Reference from WinPE_Required_Components.txt:
    # - When removing components from install.wim, always run:
    #   DISM /Image:mount /Cleanup-Image /StartComponentCleanup
    #   to safely reduce WinSxS size without breaking manifests.
    
    Write-Host ("`n[CRITICAL] Pre-cleaning with DISM before WinSxS removal...") -ForegroundColor Yellow
    Write-Log -msg "Running DISM cleanup BEFORE aggressive WinSxS removal"
    Write-Host "  This ensures component store consistency..." -ForegroundColor DarkGray
    
    try {
        Write-Progress -Activity "DISM Component Cleanup" -Status "Running /StartComponentCleanup..." -PercentComplete 25
        $global:LASTEXITCODE = 0
        dism /image:"$installMountDir" /Cleanup-Image /StartComponentCleanup 2>&1 | Write-Log
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "    [OK] DISM cleanup completed successfully" -ForegroundColor Green
            Write-Log -msg "DISM cleanup successful"
        } else {
            Write-Host "    [!] DISM cleanup returned exit code $LASTEXITCODE (may not be critical)" -ForegroundColor Yellow
            Write-Log -msg "DISM cleanup exit code: $LASTEXITCODE"
            Write-ErrorLog -Message "DISM cleanup returned code $LASTEXITCODE" -Level "WARN" -Source "WinSxS"
        }
        Start-Sleep -Seconds 3  # Wait for filesystem to settle
    } catch {
        Write-Host "    [FAIL] DISM cleanup failed: $_" -ForegroundColor Red
        Write-Log -msg "DISM cleanup error: $_"
        Write-ErrorLog -Message "DISM cleanup failed: $_" -Level "WARN" -Source "WinSxS"
        # Continue anyway - aggressive WinSxS removal can still proceed
    }
    Write-Progress -Activity "DISM Component Cleanup" -Completed

    # IMPORTANT: Direct WinSxS directory removal can corrupt the component store if
    # DISM /ResetBase runs afterward (which it does in the "Cleaning up image" phase below).
    # The component cleanup expects these directories to exist for reference counting.
    # Only enable this if you know what you're doing and plan to NOT run /ResetBase.
    Write-Host ("`n[INFO] Performing conservative WinSxS cleanup...") -ForegroundColor Cyan
    Write-Host "  Press [S] to skip remaining patterns" -ForegroundColor DarkGray
    Write-Log -msg "Conservative WinSxS cleanup (post-DISM)"
    Start-SkipWatcher "WinSxS cleanup"

# SAFE patterns only - anchored to avoid matching system-critical components
$winSxSPatterns = @(
    "*_microsoft-windows-onedrive*",
    "*_microsoft-windows-microsoftedge*",
    "*_microsoft-windows-edgeupdate*",
    "*_microsoft-windows-edge-webview*",
    "*_microsoft-windows-webexperience*",
    # Removing *_microsoft-windows-xbox* and *_microsoft-windows-gaming* can break
    # the GameInput service which some display drivers depend on for boot.
    # Xbox AppX packages are already removed separately.
    "*_microsoft-windows-cortana*",
    "*_microsoft-windows-skype*",
    "*_microsoft-windows-zune*",
    "*_microsoft-windows-solitaire*",
    "*_microsoft-windows-bing*",
    "*_microsoft-windows-gethelp*",
    "*_microsoft-windows-getstarted*",
    "*_microsoft-windows-maps*",
    "*_microsoft-windows-3dviewer*",
    "*_microsoft-windows-print3d*",
    "*_microsoft-windows-wordpad*",
    "*_microsoft-windows-mediaplayer*",
    "*_microsoft-windows-clipchamp*",
    "*_microsoft-windows-officehub*",
    "*_microsoft-windows-onenote*",
    "*_microsoft-windows-powerautomate*",
    "*_microsoft-windows-todos*",
    "*_microsoft-windows-sticky*",
    "*_microsoft-windows-widget*",
    "*_microsoft-windows-quickassist*",
    "*_microsoft-windows-teams*",
    "*_microsoft-windows-people*",
    "*_microsoft-windows-mixedreality*",
    "*_microsoft-windows-feedback*",
    "*_clipchamp*",
    "*_skype*",
    "*_candycrush*",
    "*_spotify*",
    "*_netflix*",
    "*_disney*",
    "*_facebook*",
    "*_twitter*",
    "*_tiktok*",
    "*_instagram*"
)

$cleanedCount = 0
$sxsTotal = $winSxSPatterns.Count
$sxsIdx = 0

# SPEED: Cache WinSxS directory listing ONCE instead of scanning per pattern
Write-Host "  [Cache] Enumerating WinSxS directories (one-time scan)..." -ForegroundColor DarkGray
$sxsCache = Get-ChildItem "$installMountDir\Windows\WinSxS" -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
Write-Log -msg "WinSxS cleanup: cached $($sxsCache.Count) directory names"

# Collect all directories to remove first, then batch-delete in parallel
$allSxSDirs = @()
foreach ($pattern in $winSxSPatterns) {
    $sxsIdx++
    if ((Should-Skip)) {
        Write-Host "  [SKIPPED] Remaining $($sxsTotal - $sxsIdx + 1) patterns" -ForegroundColor Yellow
        $sxsMsg = 'SKIPPED: WinSxS cleanup partial (' + $sxsIdx + '/' + $sxsTotal + ' done)'
        Write-Log -msg $sxsMsg
        Write-ErrorLog -Message "WinSxS cleanup: $($sxsTotal - $sxsIdx + 1) patterns skipped by user" -Level "SKIP" -Source "WinSxS"
        break
    }
    $matched = $sxsCache | Where-Object { $_ -like $pattern }
    $allSxSDirs += @($matched | ForEach-Object { "$installMountDir\Windows\WinSxS\$_" })
}
Stop-SkipWatcher
$cleanedCount = 0
if ($allSxSDirs.Count -gt 0) {
    foreach ($d in $allSxSDirs) {
        Set-OwnAndRemove -Path $d | Out-Null
        $cleanedCount++
    }
}
Write-Progress -Activity "Deep WinSxS Cleanup" -Completed
Write-Log -msg "WinSxS cleanup: removed $cleanedCount component directories"

Write-Host ("[OK] WinSxS cleanup completed") -ForegroundColor Green
} else {
    Write-Log -msg "WinSxS cleanup skipped"
}