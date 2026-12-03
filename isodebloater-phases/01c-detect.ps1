# Resolve Image Info
$WimDetails = Get-WimDetails -MountPath $installMountDir
if (-not $WimDetails) { $WimDetails = [PSCustomObject]@{ BuildNumber = $null; Language = $null } }

# Fallback 1: Try Get-ImageInfo if Get-Intl returned nothing
if (-not $WimDetails.BuildNumber -or -not $WimDetails.Language) {
    Write-Host "  Get-Intl failed, trying Get-ImageInfo..." -ForegroundColor DarkGray
    try {
        $imgInfo = dism /Image:"$installMountDir" /Get-ImageInfo /English 2>&1 | Out-String
        Write-Log -msg "DISM Get-ImageInfo fallback:`n$imgInfo"
        if (-not $WimDetails.BuildNumber) {
            $bMatch = [regex]::Match($imgInfo, 'Version\s*:\s*\d+\.\d+\.(\d+)\.\d+')
            if ($bMatch.Success) { $WimDetails.BuildNumber = $bMatch.Groups[1].Value }
        }
        if (-not $WimDetails.Language) {
            $lMatch = [regex]::Match($imgInfo, '(?i)Languages\s*:\s*([a-z]{2}-[A-Z]{2})')
            if ($lMatch.Success) { $WimDetails.Language = $lMatch.Groups[1].Value }
        }
    } catch { Write-Log -msg "Get-ImageInfo fallback failed: $_" }
}

# Fallback 2: Detect language from ISO folder structure
if (-not $WimDetails.Language) {
    Write-Host "  Language detection failed, checking ISO folder structure..." -ForegroundColor DarkGray
    $langDir = Get-ChildItem "$installMountDir\Windows\System32" -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-z]{2}-[A-Z]{2}$' } | Select-Object -First 1
    if ($langDir) {
        $WimDetails.Language = $langDir.Name
        Write-Log -msg "Detected language from folder structure: $($WimDetails.Language)"
    }
}

# Apply defaults for anything still missing
if (-not $WimDetails.Language) {
    Write-Host "  Language could not be detected - defaulting to en-US" -ForegroundColor Yellow
    $WimDetails.Language = "en-US"
    Write-Log -msg "WARN: Language defaulted to en-US"
}
if (-not $WimDetails.BuildNumber) {
    if (-not $noPrompt) {
        Write-Host "  Build number could not be auto-detected." -ForegroundColor Yellow
        $manualBuild = Read-Host "  Enter Windows build number (e.g. 19045 for 22H2, 26100 for 24H2)"
        if ($manualBuild -match '^\d{4,6}$') { $WimDetails.BuildNumber = $manualBuild }
    }
    if (-not $WimDetails.BuildNumber) {
        Write-Host ""
        Write-Host "  ==============================================================" -ForegroundColor Red
        Write-Host "  WARNING: WINDOWS BUILD NUMBER COULD NOT BE DETECTED!" -ForegroundColor Red
        Write-Host "  Falling back to 19045 (Windows 10 22H2). Debloat steps may be" -ForegroundColor Red
        Write-Host "  wrong for this image (Win11-only steps will be skipped)." -ForegroundColor Red
        Write-Host "  ==============================================================" -ForegroundColor Red
        Write-Host ""
        $WimDetails.BuildNumber = "19045"
        Write-Log -msg "WARN: Build number NOT detected - using FALLBACK 19045 (Windows 10 22H2)"
        if ($noPrompt) { Write-Host "  [UNATTENDED] Continuing with build 19045 - verify this matches your ISO." -ForegroundColor Red }
    }
}

$langCode = $WimDetails.Language; Write-Log -msg "Detected Language: $langCode"
$buildNumber = $WimDetails.BuildNumber; Write-Log -msg "Detected Build Number: $buildNumber"

# Detect LTSC/LTSB edition for auto-adjustment
$isLTSC = $false
if ($winEdition -and $winEdition -match 'LTSC|LTSB') {
    $isLTSC = $true
}
if (-not $isLTSC) {
    # Fallback: try reading edition from mounted registry
    $ltLoaded = $false
    try {
        $prevEAP = $ErrorActionPreference; $ErrorActionPreference = 'SilentlyContinue'
        $null = reg query HKLM\zSOFTWARE 2>$null; $regRC = $LASTEXITCODE
        $ErrorActionPreference = $prevEAP
        if ($regRC -eq 0) {
            Write-Log -msg "Unloading previously loaded zSOFTWARE hive"
            reg unload HKLM\zSOFTWARE 2>$null | Out-Null
        }
        reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>$null | Out-Null
        $ltLoaded = ($LASTEXITCODE -eq 0)
        if ($ltLoaded) {
            $match = reg query "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion" /v "EditionID" 2>$null | Select-String "EditionID"
            $edId = if ($match) { $match.ToString() } else { "" }
            if ($edId -match 'EnterpriseS|IoTEnterpriseS|EnterpriseSN') { $isLTSC = $true }
        }
    } catch {} finally {
        if ($ltLoaded) { reg unload HKLM\zSOFTWARE 2>$null | Out-Null }
    }
}
if ($isLTSC) {
    Write-Host "[LTSC/LTSB DETECTED] Adjusting for pre-debloated edition..." -ForegroundColor Cyan
    Write-Log -msg "LTSC/LTSB detected - will auto-skip servicing stack operations"
}

Write-Host
