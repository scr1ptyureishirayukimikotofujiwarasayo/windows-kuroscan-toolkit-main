# Helpers-dism.ps1 — DISM wrappers, retry logic, idle wait, AppX cache

# Function to invoke DISM commands with PowerShell cmdlet / DISM CLI fallback
function Invoke-DismFailsafe {
    param([scriptblock]$PS, [scriptblock]$Dism)
    $psFailed = $false
    if ($useDISM -ieq "yes") {
        $global:LASTEXITCODE = 0
        & $Dism 2>&1 | Write-Log
        if ($LASTEXITCODE -ne 0) {
            Write-Log -msg "DISM fallback exited with code $LASTEXITCODE"
            throw "DISM operation failed with exit code $LASTEXITCODE"
        }
        return $true
    } else {
        try {
            $global:LASTEXITCODE = 0
            & $PS 2>&1 | Write-Log
            if ($LASTEXITCODE -eq 0) { return $true }
        } catch {
            $psFailed = $true
            Write-Log -msg "PS cmdlet threw, falling back to DISM CLI: $_"
        }
        if ($psFailed) {
            $global:LASTEXITCODE = 0
            & $Dism 2>&1 | Write-Log
            if ($LASTEXITCODE -ne 0) {
                Write-Log -msg "DISM fallback exited with code $LASTEXITCODE"
                throw "DISM operation failed with exit code $LASTEXITCODE"
            }
            return $true
        }
        # PS cmdlet ran but returned non-zero exit code — fall back to DISM CLI
        $global:LASTEXITCODE = 0
        & $Dism 2>&1 | Write-Log
        if ($LASTEXITCODE -ne 0) {
            Write-Log -msg "DISM fallback exited with code $LASTEXITCODE"
            throw "DISM operation failed with exit code $LASTEXITCODE"
        }
        return $true
    }
}

# Aggressively dismount any WIM mounted at or near a mount path, plus remove the folder
function Clear-MountPoint {
    param([string]$MountDir, [string]$WimPath)
    if ([string]::IsNullOrWhiteSpace($MountDir)) { return }
    Write-Log -msg "Clear-MountPoint: cleaning $MountDir"
    $foundAny = $false
    $allMounted = Get-WindowsImage -Mounted -ErrorAction SilentlyContinue
    if ($allMounted) {
        foreach ($m in $allMounted) {
            Write-Log -msg "Clear-MountPoint: dismounting PS mount at $($m.Path) -> $($m.ImagePath)"
            try { Dismount-WindowsImage -Path $m.Path -Discard -ErrorAction Stop | Out-Null } catch {
                Write-Log -msg "Clear-MountPoint: Dismount-WindowsImage failed: $_"
            }
            $foundAny = $true
        }
        Start-Sleep -Seconds 2
    }
    $global:LASTEXITCODE = 0
    & dism.exe /cleanup-mountpoints 2>&1 | Write-Log
    $global:LASTEXITCODE = 0
    $out = & dism.exe /unmount-image /mountdir:"$MountDir" /discard 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        Write-Log -msg "Clear-MountPoint: dism /unmount-image returned $LASTEXITCODE - may be already gone"
    }
    Start-Sleep -Seconds 2
    $regBase = "HKLM\SOFTWARE\Microsoft\WIMMount\Mounted Images"
    $regQry = reg query "$regBase" 2>$null
    if ($LASTEXITCODE -eq 0 -and $regQry) {
        foreach ($line in $regQry) {
            if ($line -match '^\s+(\{[^}]+\})\s+REG_MULTI_SZ\s+(.+)') {
                $entName = $matches[1]
                $entData = $matches[2]
                if ($entData -match [regex]::Escape($MountDir) -or ($WimPath -and $entData -match [regex]::Escape($WimPath))) {
                    Write-Log -msg "Clear-MountPoint: deleting orphaned registry mount entry $entName"
                    reg delete "$regBase" /v $entName /f 2>&1 | Out-Null
                    $foundAny = $true
                }
            }
        }
        if ($foundAny) { Start-Sleep -Seconds 2 }
    }
    if (Test-Path $MountDir) {
        Set-OwnAndRemove -Path $MountDir | Out-Null
        Start-Sleep -Seconds 1
    }
    if (Test-Path $MountDir) {
        Start-Sleep -Seconds 3
        $global:LASTEXITCODE = 0
        & dism.exe /unmount-image /mountdir:"$MountDir" /discard 2>&1 | Out-Null
        Set-OwnAndRemove -Path $MountDir | Out-Null
    }
}

function Invoke-DismWithTimeout {
    param(
        [string]$Description,
        [scriptblock]$PowerShellCmd,
        [scriptblock]$DismCmd,
        # NOTE: -TimeoutSeconds is currently unused. The scriptblocks rely on session
        # functions/variables, so they are invoked inline instead of via Start-Job/process
        # (which would need serializable commands). Kept for call-site compatibility.
        [int]$TimeoutSeconds = 600,
        [bool]$AllowSkip = $true
    )
    $script:CurrentPhase = $Description
    $script:SkipRequested = $false
    if ($AllowSkip) {
        Write-Host "  [S=skip] $Description..." -ForegroundColor DarkGray
        Start-SkipWatcher $Description
    } else {
        Write-Host "  $Description..." -ForegroundColor DarkGray
    }
    $result = $null
    $dismFailed = $false
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $maxRetries = 2
    $retry = 0
    while ($retry -le $maxRetries) {
        if ($AllowSkip -and (Should-Skip)) {
            Write-Host "  [SKIPPED] $Description" -ForegroundColor Yellow
            Write-Log -msg "SKIPPED: $Description (user requested skip)"
            Write-ErrorLog -Message "$Description - skipped by user" -Level "SKIP" -Source "DISM"
            Stop-SkipWatcher
            return $false
        }
        try {
            # Execute via PS cmdlet or DISM CLI directly (no string reconstruction to avoid injection/quoting bugs)
            if ($useDISM -ieq "yes") {
                $global:LASTEXITCODE = 0
                & $DismCmd 2>&1 | Write-Log
                $exitCode = $LASTEXITCODE
            } else {
                $exitCode = 0
                & $PowerShellCmd 2>&1 | Write-Log
                $exitCode = $LASTEXITCODE
            }
            $dismFailed = ($exitCode -ne 0)
            if ($dismFailed) {
                Write-Log -msg "$Description exited with code $exitCode"
            }
            break
        } catch {
            Write-Log -msg "DISM error for '$Description': $_"
            Write-ErrorLog -Message "DISM error: $Description - $_" -Level "ERROR" -Source "DISM"
            $retry++
            if ($retry -le $maxRetries) {
                Write-Host "  Retrying ($retry/$maxRetries)..." -ForegroundColor Yellow
                Start-Sleep -Seconds 3
            }
        }
    }
    if ($retry -gt $maxRetries) {
        if ($AllowSkip) {
            Write-Host "  [FAILED] $Description (skipping after $maxRetries retries)" -ForegroundColor Red
            Write-Log -msg "FAILED (SKIPPED): $Description"
            Write-ErrorLog -Message "$Description - failed after retries, auto-skipped" -Level "ERROR" -Source "DISM"
            Stop-SkipWatcher
            return $false
        } else {
            Stop-SkipWatcher
            throw "Failed after $maxRetries retries: $Description"
        }
    }
    $sw.Stop()
    Write-Log -msg "Completed: $Description ($([math]::Round($sw.Elapsed.TotalSeconds,1))s)"
    Stop-SkipWatcher
    return (-not $dismFailed)
}

# Retry wrapper for DISM Get- cmdlets that fail with "file in use"
function Invoke-DismRetryGet {
    param(
        [scriptblock]$ScriptBlock,
        [int]$MaxRetries = 2,
        [int]$DelaySeconds = 1
    )
    for ($a = 0; $a -lt $MaxRetries; $a++) {
        try {
            $result = & $ScriptBlock
            return $result
        } catch {
            if ($_.Exception.Message -match 'being used by another process|access is denied|busy|locked') {
                if ($a -lt $MaxRetries - 1) {
                    Write-Log -msg "DISM busy, retrying ($($a+1)/$MaxRetries)..."
                    Start-Sleep -Seconds $DelaySeconds
                } else {
                    Write-Log -msg "DISM still busy after $MaxRetries retries, skipping"
                    return $null
                }
            } else {
                Write-Log -msg "DISM error: $_"
                return $null
            }
        }
    }
    return $null
}
