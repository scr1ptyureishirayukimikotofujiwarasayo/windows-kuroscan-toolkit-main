# Files inside a mounted WIM (img0.jpg, system DLLs, themes, default sounds...)
# are owned by TrustedInstaller and frequently read-only, so a plain
# Copy-Item -Force fails with "Access to the path ... is denied"
# (UnauthorizedAccessException). -Force clears read-only/hidden but cannot beat
# a denying ACL. Take ownership + grant Administrators full control + clear the
# read-only attribute first. Works on the live (mounted) offline image path.
function Unlock-ImagePath {
    param([string]$path)
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return }
    & takeown.exe /f "$path" /a 2>&1 | Out-Null
    # S-1-5-32-544 = BUILTIN\Administrators (locale-independent)
    & icacls.exe "$path" /grant "*S-1-5-32-544:F" /c /q 2>&1 | Out-Null
    try {
        $it = Get-Item -LiteralPath $path -Force -EA Stop
        if (-not $it.PSIsContainer -and ($it.Attributes -band [System.IO.FileAttributes]::ReadOnly)) {
            $it.Attributes = $it.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } catch {}
}

# Copy a file INTO the mounted image, beating TrustedInstaller ACLs / read-only.
# Returns $true on success. Use this instead of Copy-Item for any file that may
# overwrite an existing protected file in the image.
function Copy-IntoImage {
    param([string]$src, [string]$dest)
    $parent = Split-Path $dest -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    if (Test-Path -LiteralPath $dest) { Unlock-ImagePath $dest }       # existing file: unlock the file
    elseif ($parent) { Unlock-ImagePath $parent }                      # new file: make the dir writable
    try { Copy-Item -LiteralPath $src -Destination $dest -Force -EA Stop; return (Test-Path -LiteralPath $dest) }
    catch { EL "Copy-IntoImage failed: ${src} -> ${dest}: $_" "WARN"; return $false }
}

function Get-WinName($v) {
    if ($v -eq "5.1") { "Windows XP" }
    elseif ($v -eq "5.2") { "Windows XP x64 / 2003" }
    elseif ($v -eq "6.0") { "Windows Vista" }
    elseif ($v -eq "6.1") { "Windows 7" }
    elseif ($v -eq "6.2") { "Windows 8" }
    elseif ($v -eq "6.3") { "Windows 8.1" }
    elseif ($v -eq "10.0") { "Windows 10/11" }
    else { "Unknown ($v)" }
}

# Detect architecture from mounted image
function Get-ImageArchitecture {
    param([string]$mnt)
    # File-based detection for mounted images.
    # ARM64 must be checked BEFORE SysWOW64 — ARM64 images contain both
    # SysArm32 (32-bit ARM layer) AND SysWOW64 (x86 emulation layer).
    if (Test-Path "$mnt\Windows\SysArm32\cmd.exe") { return "arm64" }
    if (Test-Path "$mnt\Windows\SysWOW64\cmd.exe") { return "amd64" }
    if (Test-Path "$mnt\Windows\System32\cmd.exe") { return "x86" }
    return "amd64"
}

function Get-WimArchitecture {
    param([string]$wim, [int]$idx=1)
    $info = & dism /get-wiminfo /wimfile:$wim /index:$idx /English 2>&1 | Out-String
    if ($info -match 'Architecture\s*:\s*(\S+)') {
        $arch = $matches[1].Trim().ToLower()
        if ($arch -eq "x64") { return "amd64" }
        return $arch
    }
    return "amd64"
}

# ------------------------------------------- Donor ISO helpers -------------------------------------------
function Mount-DonorISO {
    param([string]$isoPath, [string]$workFolder)
    New-Item -ItemType Directory -Path "$workFolder\iso","$workFolder\mount" -Force | Out-Null
    Write-Host "  Extracting donor ISO..." -ForegroundColor DarkGray
    $mnt = Mount-DiskImage -ImagePath $isoPath -PassThru
    if (-not $mnt) { Write-Host "  [!] Failed to mount donor ISO" -ForegroundColor Red; return $false }
    $drv = $null
    for ($i=0; $i -lt 5; $i++) { $drv = ($mnt | Get-Volume).DriveLetter; if ($drv) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $drv) { Write-Host "  [!] Failed to get drive letter for donor ISO" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoPath | Out-Null; return $false }
    & robocopy.exe "${drv}:\" "$workFolder\iso" /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    if ($LASTEXITCODE -ge 8) { EL "Robocopy failed on donor ISO $isoPath" "WARN"; Dismount-DiskImage -ImagePath $isoPath | Out-Null; return $false }
    Dismount-DiskImage -ImagePath $isoPath | Out-Null
    return $true
}

function Get-DonorWim {
    param([string]$workFolder)
    $dwim = Join-Path $workFolder "iso\sources\install.wim"
    $dep  = Join-Path $workFolder "iso\sources\install.esd"
    if ((Test-Path $dep) -and -not (Test-Path $dwim)) {
        # List editions in the ESD so the user can pick the right one
        $esdInfo = & dism /Get-WimInfo /WimFile:$dep /English 2>&1 | Out-String
        $editions = @()
        $esdInfo -split "`n" | ForEach-Object {
            if ($_ -match 'Index\s*:\s*(\d+)') { $idx = $matches[1].Trim() }
            if ($_ -match 'Name\s*:\s*(.+)'   ) { $editions += [PSCustomObject]@{ Index = [int]$idx; Name = $matches[1].Trim() } }
        }
        $chosenIdx = 1
        if ($editions.Count -gt 1) {
            Write-Host "  Donor ESD contains multiple editions:" -ForegroundColor Cyan
            $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
            $pick = Read-Host "  Select donor edition index (default: 1)"
            $pick = $pick.Trim()
            if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) {
                $chosenIdx = [int]$pick
            } else {
                Write-Host "  Invalid selection, using index 1." -ForegroundColor Yellow
            }
        }
        Write-Host "  Converting donor ESD (index $chosenIdx) to WIM..." -ForegroundColor Yellow
        dism /Export-Image /SourceImageFile:$dep /SourceIndex:$chosenIdx /DestinationImageFile:$dwim /Compress:max /CheckIntegrity 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { EL "ESD conversion failed for $workFolder" "WARN"; return $null }
        Remove-Item $dep -Force
    }
    if (Test-Path $dwim) { return $dwim }
    return $null
}

function Mount-DonorWim {
    param([string]$wimPath, [string]$mountDir, [int]$Index = 0)
    $idx = if ($Index -gt 0) { $Index } elseif ($script:sourceIndex -gt 0) { $script:sourceIndex } else { 1 }
    Write-Host "  Mounting donor WIM index $idx (read-only)..." -ForegroundColor DarkGray
    dism /mount-image /imagefile:$wimPath /index:$idx /mountdir:$mountDir /readonly 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0 -and (Test-Path "$mountDir\Windows")) { return $true }
    return $false
}

function Unmount-DonorWim {
    param([string]$mountDir)
    Write-Host "  Unmounting donor WIM..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$mountDir /discard 2>&1 | Out-Null
}

function Cleanup-Donor {
    param([string]$workFolder)
    Write-Host "  Cleaning up donor files..." -ForegroundColor DarkGray
    Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
}

function Get-FeatureList {
    param([string]$mnt)
    $raw = & dism /image:$mnt /Get-Features /English 2>&1
    $feats = @(); $fname = ""; $fstate = ""
    foreach ($l in $raw) {
        if ($l -match "Feature Name\s*:\s*(.+)") { $fname = $matches[1].Trim() }
        if ($l -match "State\s*:\s*(.+)") { $fstate = $matches[1].Trim(); if ($fname -and $fstate) { $feats += [PSCustomObject]@{Name=$fname; State=$fstate}; $fname=""; $fstate="" } }
    }
    return $feats
}

function Get-EnabledFeatures {
    param([string]$mnt)
    $raw = & dism /image:$mnt /Get-Features /English 2>&1
    $feats = @{}; $fname = ""
    foreach ($l in $raw) {
        if ($l -match "Feature Name\s*:\s*(.+)") { $fname = $matches[1].Trim() }
        if ($l -match "State\s*:\s*Enabled" -and $fname) { $feats[$fname] = $true; $fname = "" }
        if ($l -match "State\s*:\s*Disabled" -and $fname) { $fname = "" }
    }
    return $feats
}

function Get-PackageList {
    param([string]$mnt)
    $raw = & dism /image:$mnt /Get-Packages /English 2>&1
    $pkgs = @(); $pname = ""; $pstate = ""; $pRelease = ""; $pTime = ""
    foreach ($l in $raw) {
        if ($l -match "Package Name\s*:\s*(.+)") { $pname = $matches[1].Trim() }
        if ($l -match "State\s*:\s*(.+)") { $pstate = $matches[1].Trim() }
        if ($l -match "Release Type\s*:\s*(.+)") { $pRelease = $matches[1].Trim() }
        if ($l -match "Install Time\s*:\s*(.+)" -and $pname) {
            $pTime = $matches[1].Trim()
            $pkgs += [PSCustomObject]@{Name=$pname; State=$pstate; ReleaseType=$pRelease; InstallTime=$pTime}
            $pname=""; $pstate=""; $pRelease=""; $pTime=""
        }
    }
    return $pkgs
}

# ========================================== Component Dependency Analyzer ==========================================
function Get-PackageDependencyTree {
    param([string]$mountDir)
    Write-Host "  Building dependency tree from servicing database..." -ForegroundColor DarkGray
    reg query HKLM\zT_D 2>$null | Out-Null
    $hiveLoaded = ($LASTEXITCODE -eq 0)
    if (-not $hiveLoaded) {
        reg load HKLM\zT_D "$mountDir\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
        $hiveLoaded = ($LASTEXITCODE -eq 0)
    }
    if (-not $hiveLoaded) { Write-Host "[!] Failed to load SOFTWARE hive for dependency analysis" -ForegroundColor Red; return @{} }

    $cbsKey = "HKLM\zT_D\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages"
    $regOutput = reg query $cbsKey 2>$null
    $pkgKeys = @($regOutput | Where-Object { $_ -match 'HKEY_' } | ForEach-Object { $_.Trim() })
    $total = $pkgKeys.Count; $cur = 0
    $graph = @{}  # { pkgName => { Dependents=[...], Dependencies=[...], Risk=..., Visibility=... } }

    foreach ($keyLine in $pkgKeys) {
        $cur++
        if ($cur % 200 -eq 0) { Write-Host "`r  Scanning packages: $cur/$total" -NoNewline -ForegroundColor DarkGray }
        $fullKey = $keyLine.Trim()
        $pkgName = $fullKey -replace '^.*\\Packages\\', ''
        if (-not $pkgName -or $graph[$pkgName]) { continue }

        $info = @{ Dependents=@(); Dependencies=@(); Risk=""; Visibility=1 }

        $dependentsRaw = (reg query "$fullKey" /v Dependents 2>$null | Out-String) -replace "`r`n\s+", "`r`n"
        if ($dependentsRaw -match 'Dependents\s+REG_MULTI_SZ\s+(.*)') {
            $info.Dependents = @($matches[1] -split '\s{2,}|\0' | Where-Object { $_ -and $_ -ne '(value not set)' } | ForEach-Object { $_.Trim() })
        }

        $depsRaw = (reg query "$fullKey" /v Dependencies 2>$null | Out-String) -replace "`r`n\s+", "`r`n"
        if ($depsRaw -match 'Dependencies\s+REG_MULTI_SZ\s+(.*)') {
            $info.Dependencies = @($matches[1] -split '\s{2,}|\0' | Where-Object { $_ -and $_ -ne '(value not set)' } | ForEach-Object { $_.Trim() })
        }

        $visRaw = reg query "$fullKey" /v Visibility 2>$null | Out-String
        if ($visRaw -match 'Visibility\s+REG_DWORD\s+0x(\d+)') { $info.Visibility = [int]("0x$($matches[1])") }

        # Risk assessment
        $n = $pkgName.ToLower()
        $info.Risk = if ($n -match 'microsoft-windows-(core|foundation|kernel|boot|winpe|servicingstack|client-drivers|system32)') { "Critical" }
        elseif ($n -match 'microsoft-windows-(client-desktop-required|networking|security|shell)') { "High" }
        elseif ($n -match 'microsoft-windows-(mediaplayer|internetexplorer|tabletpc|holographic|hello-face)') { "Medium" }
        elseif ($n -match 'microsoft-windows-(language|speech|fonts|wallpaper|retaildemo)') { "Low" }
        elseif ($n -match 'microsoft-windows-(notepad|wordpad|calculator|paint|stepsrecorder|powershell-ise|quickassist)') { "Safe" }
        else { "Medium" }

        # Escalate: if it has dependents, bump risk
        if ($info.Dependents.Count -gt 0) {
            if ($info.Risk -eq "Safe") { $info.Risk = "Low" }
            elseif ($info.Risk -eq "Low") { $info.Risk = "Medium" }
            elseif ($info.Risk -eq "Medium") { $info.Risk = "High" }
            elseif ($info.Risk -eq "High") { $info.Risk = "Critical" }
        }
        # Hidden packages are usually system-critical
        if ($info.Visibility -ne 1) { $info.Risk = "Critical" }

        $graph[$pkgName] = $info
    }
    Write-Host "`r  Scanned $total packages                                     " -ForegroundColor DarkGray
    if ($hiveLoaded) { reg unload HKLM\zT_D 2>&1 | Out-Null }
    return $graph
}

function Show-DependencySummary {
    param([string[]]$SelectedPackages, [hashtable]$DepGraph, [string]$mountDir)
    if ($SelectedPackages.Count -eq 0) { return }
    if ($DepGraph.Count -eq 0) { Write-Host "  Dependency data unavailable — proceeding without analysis." -ForegroundColor Yellow; return }

    $colors = @{ Critical="Red"; High="Yellow"; Medium="DarkYellow"; Low="DarkGray"; Safe="Green" }
    Write-Host "`n  === Dependency Analysis ===`n" -ForegroundColor Cyan

    foreach ($pkg in $SelectedPackages) {
        $info = $DepGraph[$pkg]
        if (-not $info) {
            Write-Host "  [ ? ] $pkg  (not found in servicing database)" -ForegroundColor DarkGray
            continue
        }
        $color = $colors[$info.Risk]
        $depCount = $info.Dependents.Count
        $pkgShort = if ($pkg.Length -gt 90) { $pkg.Substring(0,87) + "..." } else { $pkg }

        Write-Host "  [$($info.Risk.ToUpper())] " -NoNewline -ForegroundColor $color
        Write-Host $pkgShort -ForegroundColor White

        if ($depCount -gt 0) {
            Write-Host "    -> $depCount package(s) depend on this. Removing it will break:" -ForegroundColor Yellow
            $info.Dependents | Select-Object -First 5 | ForEach-Object {
                $d = if ($_.Length -gt 85) { $_.Substring(0,82) + "..." } else { $_ }
                Write-Host "       - $d" -ForegroundColor Yellow
            }
            if ($depCount -gt 5) { Write-Host "       ... and $($depCount - 5) more" -ForegroundColor DarkGray }
        }
        if ($info.Dependencies.Count -gt 0) {
            Write-Host "    -> Requires $($info.Dependencies.Count) other package(s) to function" -ForegroundColor DarkGray
        }
        Write-Host ""
    }

    Write-Host "  Risk Legend:" -ForegroundColor Cyan
    Write-Host "    " -NoNewline; Write-Host "SAFE    " -NoNewline -ForegroundColor Green; Write-Host "- Standalone app/tool. No dependents." -ForegroundColor White
    Write-Host "    " -NoNewline; Write-Host "LOW     " -NoNewline -ForegroundColor DarkGray; Write-Host "- Minor feature. Few or no dependents." -ForegroundColor White
    Write-Host "    " -NoNewline; Write-Host "MEDIUM  " -NoNewline -ForegroundColor DarkYellow; Write-Host "- Feature with some dependents. Proceed with caution." -ForegroundColor White
    Write-Host "    " -NoNewline; Write-Host "HIGH    " -NoNewline -ForegroundColor Yellow; Write-Host "- System component with dependents. May cause instability." -ForegroundColor White
    Write-Host "    " -NoNewline; Write-Host "CRITICAL" -NoNewline -ForegroundColor Red; Write-Host "- Core system. Removal WILL break Windows." -ForegroundColor White
}

# ------------------------------------------- Interactive selector (reusable) -------------------------------------------
function Invoke-InteractiveSelector {
    param([string]$title, [object[]]$items, [string]$itemLabelProperty="Name",
          [hashtable]$descriptions=$null, [int]$pageSize=12)
    $sel = @{}; $pg = 0; $tp = [math]::Ceiling($items.Count/$pageSize); $cl = 0
    $k = $null
    do {
        Clear-Host
        Write-Host "$title  Page $($pg+1)/$tp  SPACE=toggle ENTER=confirm Q=quit`n" -ForegroundColor Yellow
        $s = $pg*$pageSize; $e = [math]::Min($s+$pageSize-1, $items.Count-1)
        for ($i=$s; $i -le $e; $i++) {
            $label = if ($itemLabelProperty -and $items[$i].$itemLabelProperty) { $items[$i].$itemLabelProperty } else { "$($items[$i])" }
            $desc = if ($descriptions -and $label -and $descriptions[$label]) { "  -- $($descriptions[$label])" } else { "" }
            if ($label.Length -gt 85) { $label = $label.Substring(0,82) + "..." }
            Write-Host "$(if($i -eq $cl){'>'}else{' '}) $(if($sel[$i]){'[X]'}else{'[ ]'}) $label$desc" -ForegroundColor $(if($i -eq $cl){'Cyan'}else{'White'})
        }
        $k = [Console]::ReadKey($true)
        switch ($k.Key) {
            "UpArrow"   { $cl = [math]::Max($s, $cl-1) }
            "DownArrow" { $cl = [math]::Min($e, $cl+1) }
            "Spacebar"  { $sel[$cl] = -not $sel[$cl] }
            "PageUp"    { $pg = [math]::Max(0, $pg-1); $cl = $pg*$pageSize }
            "PageDown"  { $pg = [math]::Min($tp-1, $pg+1); $cl = $pg*$pageSize }
            "Q"         { $sel.Clear() }
        }
    } while ($k.Key -ne "Enter" -and $k.Key -ne "Q")
    return @{ Selected = $sel; Items = $items }
}
