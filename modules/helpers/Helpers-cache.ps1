# Helpers-cache.ps1 — DISM idle wait and AppX package cache

# ============================================================
# DISM IDLE WAIT -- wait for any background dism.exe to finish
# before starting a new DISM operation. Prevents 60-second hangs
# caused by WIM session lock contention after heavy DISM work.
# ============================================================
function Wait-ForDismIdle {
    param([int]$MaxWaitSeconds = 30, [int]$PollMs = 300)
    $deadline = [datetime]::Now.AddSeconds($MaxWaitSeconds)
    $waited   = $false
    while ([datetime]::Now -lt $deadline) {
        $running = @(Get-Process -Name "dism" -ErrorAction SilentlyContinue | Where-Object { -not $_.HasExited })
        if ($running.Count -eq 0) {
            if ($waited) { Write-Log -msg "Wait-ForDismIdle: DISM idle, continuing" }
            return
        }
        if (-not $waited) { Write-Log -msg "Wait-ForDismIdle: waiting for $($running.Count) dism.exe process(es) to exit..." }
        $waited = $true
        Start-Sleep -Milliseconds $PollMs
    }
    Write-Log -msg "Wait-ForDismIdle: timed out after ${MaxWaitSeconds}s, proceeding anyway"
}

# ============================================================
# GLOBAL APPX CACHE ACCESSOR
# Retrieves the cached AppX package list populated in phase 6.
# Falls back to a live DISM query only if no cache is available.
# ============================================================
function Get-CachedAppxPackages {
    param([string]$MountPath)
    if ($script:cachedAppxPackages -ne $null -and $script:cachedAppxMountPath -eq $MountPath) {
        Write-Log -msg "Get-CachedAppxPackages: using cached list ($($script:cachedAppxPackages.Count) items)"
        return $script:cachedAppxPackages
    }
    Write-Log -msg "Get-CachedAppxPackages: no cache for '$MountPath', querying DISM..."
    Wait-ForDismIdle
    try {
        $list = @(Get-ProvisionedAppxPackage -Path $MountPath -ErrorAction Stop)
        $script:cachedAppxPackages  = $list
        $script:cachedAppxMountPath = $MountPath
        Write-Log -msg "Get-CachedAppxPackages: cached $($list.Count) items"
        return $list
    } catch {
        Write-Log -msg "Get-CachedAppxPackages: query failed: $_"
        return @()
    }
}
