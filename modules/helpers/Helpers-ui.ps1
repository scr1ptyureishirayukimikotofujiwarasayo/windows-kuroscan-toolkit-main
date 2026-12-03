# Helpers-ui.ps1  - User prompts, parameter validation, skip watcher

# Confirmation Function
function Get-Confirmation {
    param([string]$Question, [bool]$DefaultValue = $true, [string]$Description = "")
    $defaultText = if ($DefaultValue) { "Y" } else { "N" }
    $optionsText = if ($DefaultValue) { "Y/n" } else { "y/N" }
    do {
        Write-Host "$Question" -ForegroundColor Cyan -NoNewline
        if ($Description) { Write-Host " - $Description" -ForegroundColor DarkGray -NoNewline }
        Write-Host " ($optionsText): " -ForegroundColor White -NoNewline
        $answer = Read-Host
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Host "Using default: $defaultText" -ForegroundColor Yellow
            return $DefaultValue
        }
        $answer = $answer.ToUpper()
        if ($answer -eq 'Y') { return $true }
        if ($answer -eq 'N') { return $false }
        Write-Warning "Invalid input. Enter 'Y' for Yes, 'N' for No, or Enter for default ($defaultText)."
    } while ($true)
}

# Parameter Value Validation Function
function Get-ParameterValue {
     param( [string]$ParameterValue, [bool]$DefaultValue, [string]$Question, [string]$Description )
     if ([string]::IsNullOrWhiteSpace($ParameterValue)) {
         # No value passed  - fall through to interactive prompt or return default
     } else {
         # A value was explicitly passed via CLI parameter
         if ($ParameterValue -eq "yes" -or $ParameterValue -eq "true")  { return $true }
         if ($ParameterValue -eq "no"  -or $ParameterValue -eq "false") { return $false }
         # Unknown value  - treat as not set, fall through to prompt
     }
     # No value provided and no CLI override: use default in headless mode, otherwise prompt
     if ($noPrompt) { return $DefaultValue }
     $ynHint = if ($DefaultValue) { "Y/n" } else { "y/N" }
    $answer = Read-Host "`n$Question ($Description) [$ynHint] (b=back, cancel=abort)"
    if ($answer -eq 'cancel' -or $answer -eq 'CANCEL') {
        Write-Host "Debloat cancelled by user." -ForegroundColor Yellow
        Write-Log -msg "User cancelled during prompt: $Question"
        Remove-TempFiles
        Pause
        Exit
    }
    if ($answer -eq 'b' -or $answer -eq 'back') {
        Write-Host "Going back to previous option..." -ForegroundColor Yellow
        return 'BACK'
    }
    return Get-Confirmation -Question $Question -DefaultValue $DefaultValue -Description $Description
}

# Cleanup Function
function Remove-TempFiles {
    # Guard: only clean paths that are within our expected temp root
    $tempRoot = "$env:SystemDrive\WIDTemp"
    if (-not $installMountDir -or -not $destinationPath) { return }

    # Validate paths are under WIDTemp to prevent accidental system-wide deletes
    if ($installMountDir -notlike "$tempRoot\*" -and $installMountDir -ne $tempRoot) {
        Write-Log -msg "Remove-TempFiles: installMountDir '$installMountDir' is outside temp root  - skipping"
        return
    }
    if ($destinationPath -notlike "$tempRoot\*" -and $destinationPath -ne $tempRoot) {
        Write-Log -msg "Remove-TempFiles: destinationPath '$destinationPath' is outside temp root  - skipping"
        return
    }

    $mountDirs = @($installMountDir, "$env:SystemDrive\WIDTemp\mountdir\bootWIM")
    foreach ($md in $mountDirs) {
        if (Test-Path "$md\Windows") {
            try { dism /unmount-image /mountdir:"$md" /discard 2>&1 | Out-Null } catch {}
        }
    }
    Remove-Item -Path $destinationPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path $installMountDir -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Remove-Item -Path "$env:SystemDrive\WIDTemp" -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    Stop-Transcript 2>&1 | Out-Null
    if (Test-Path $transcript) {
        $content = Get-Content $transcript -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch "^(Windows PowerShell transcript|Start time:|Username:|RunAs User:|Configuration|Host Application:|Process ID:|PS[A-Z]|BuildVersion:|CLRVersion:|WSManStackVersion:|SerializationVersion:|Transcript started|PS C:\\|^\*{10,}|End time:)" -and $_.Trim() }
        Add-Content $logFilePath -Value ("`n" + "="*50 + "`nTerminal Snapshot - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" + "`n" + "="*50 + "`n" + ($content -join "`n"))
        Remove-Item $transcript -Force 2>&1 | Out-Null
    }
}

# ============================================================
# PROGRESS & SKIP HELPERS
# ============================================================
$script:SkipRequested = $false
$script:CurrentPhase = ""

function Start-SkipWatcher {
    $script:SkipRequested = $false
    $script:CurrentPhase = $args[0]
}

function Stop-SkipWatcher {
    try { if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
}

function Should-Skip {
    if ($script:SkipRequested) { return $true }
    try {
        if ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            if ($key.KeyChar -eq 's' -or $key.KeyChar -eq 'S') {
                $script:SkipRequested = $true
                Write-Host "`n  [S] Skip requested..." -ForegroundColor Yellow
                return $true
            }
            # Discard any other buffered key
        }
    } catch {}
    return $false
}
