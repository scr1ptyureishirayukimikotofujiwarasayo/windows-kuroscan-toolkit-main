# tools/06h-donor-standalone.ps1 -- Donor ISO repair & recovery without manual mounting
# Each tool picks target + donor ISOs, auto-mounts both, runs the operation, commits, rebuilds

function Mount-TargetForRepair {
    param([string]$isoPath, [string]$workFolder)
    New-Item -ItemType Directory -Path $workFolder -Force | Out-Null
    $isoExtract   = Join-Path $workFolder "iso"
    $targetMount  = Join-Path $workFolder "mount"
    New-Item -ItemType Directory -Path $isoExtract, $targetMount -Force | Out-Null

    Write-Host "  Extracting target ISO..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $isoPath -PassThru
    if (-not $m) { Write-Host "  [!] Failed to mount target ISO" -ForegroundColor Red; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "  [!] Failed to get drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoPath | Out-Null; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    & robocopy.exe "${d}:\" $isoExtract /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $isoPath | Out-Null

    Get-ChildItem $isoExtract -Recurse -EA SilentlyContinue | ForEach-Object {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null

    $wim = Join-Path $isoExtract "sources\install.wim"
    $esd = Join-Path $isoExtract "sources\install.esd"
    if (-not (Test-Path $wim) -and -not (Test-Path $esd)) {
        Write-Host "  [!] No install.wim/esd found in target ISO" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    if ((Test-Path $esd) -and -not (Test-Path $wim)) {
        Write-Host "  Converting target ESD to WIM (index 1)..." -ForegroundColor DarkGray
        $eInfo = & dism /get-wiminfo /wimfile:$esd /english 2>&1 | Out-String
        $editions = @()
        $eIdx = 0
        foreach ($l in ($eInfo -split "`n")) {
            if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
            if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
        }
        $chosenIdx = 1
        if ($editions.Count -gt 1) {
            Write-Host "  Target has multiple editions:" -ForegroundColor Cyan
            $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
            $pick = Read-Host "  Select edition (default: 1)"
            $pick = $pick.Trim()
            if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $chosenIdx = [int]$pick }
        }
        dism /Export-Image /SourceImageFile:$esd /SourceIndex:$chosenIdx /DestinationImageFile:$wim /Compress:max /CheckIntegrity 2>&1 | Out-Null
    }

    $targetIdx = 1
    $eInfo = & dism /get-wiminfo /wimfile:$wim /english 2>&1 | Out-String
    $editions = @()
    $eIdx = 0
    foreach ($l in ($eInfo -split "`n")) {
        if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
        if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
    }
    if ($editions.Count -gt 1) {
        Write-Host "  Target has multiple editions:" -ForegroundColor Cyan
        $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
        $pick = Read-Host "  Select edition (default: 1)"
        $pick = $pick.Trim()
        if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $targetIdx = [int]$pick }
    }

    Write-Host "  Mounting target WIM (index $targetIdx)..." -ForegroundColor DarkGray
    dism /mount-image /imagefile:$wim /index:$targetIdx /mountdir:$targetMount 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$targetMount\Windows")) {
        Write-Host "  [!] Failed to mount target WIM (exit: $LASTEXITCODE)" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    return @{ IsoDir=$isoExtract; MountDir=$targetMount; WimPath=$wim; Index=$targetIdx; WorkFolder=$workFolder }
}

function Commit-AndRebuild {
    param([hashtable]$ctx, [string]$sourceIsoPath, [string]$suffix="repaired")
    Write-Host "`n  Saving changes to WIM..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$($ctx.MountDir) /commit 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [!] Failed to commit (exit: $LASTEXITCODE)" -ForegroundColor Red
        EL "Donor standalone: commit failed exit: $LASTEXITCODE" "ERROR"
        dism /unmount-image /mountdir:$($ctx.MountDir) /discard 2>&1 | Out-Null
        return $false
    }
    Write-Host "  [OK] Changes committed." -ForegroundColor Green

    $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
    if ($rebuild -eq 'n' -or $rebuild -eq 'N') {
        Write-Host "  The target ISO's WIM has been modified." -ForegroundColor DarkGray
        Write-Host "  Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
        return $true
    }

    $wb = Get-Command oscdimg.exe -EA SilentlyContinue
    $od = if ($wb) { $wb.Source } else {
        $pfx86 = if (${env:ProgramFiles(x86)}) { ${env:ProgramFiles(x86)} } else { "${env:ProgramFiles} (x86)" }
        $odc = Join-Path $pfx86 "Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
        if (Test-Path $odc) { $odc } else {
            $alt = Join-Path $scriptDir "oscdimg.exe"
            if (Test-Path $alt) { $alt } else { $null }
        }
    }
    if (-not $od) {
        Write-Host "  [!] oscdimg not found. The target ISO's WIM has been modified." -ForegroundColor Yellow
        return $true
    }

    $outName = [System.IO.Path]::GetFileNameWithoutExtension($sourceIsoPath)
    $outputIso = Join-Path (Split-Path $sourceIsoPath -Parent) "${outName}_${suffix}.iso"
    $efs = Join-Path $ctx.IsoDir "boot\etfsboot.com"
    $efy = Join-Path $ctx.IsoDir "efi\Microsoft\boot\efisys.bin"
    $bootData = ""
    $label = if ($outName.Length -gt 32) { $outName.Substring(0,32) } else { $outName }
    if ((Test-Path $efs) -and (Test-Path $efy)) {
        $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
    } elseif (Test-Path $efs) {
        $bootData = "-bootdata:1#p0,e,b$efs"
    }
    Write-Host "  Building ISO..." -ForegroundColor DarkGray
    $oscOpts = @('-m','-o','-h','-u2', "-l$label", $ctx.IsoDir, $outputIso)
    if ($bootData) { $oscOpts = @($bootData) + $oscOpts }
    & $od @oscOpts 2>&1 | Out-Null
    if (Test-Path $outputIso) {
        $size = [math]::Round((Get-Item $outputIso).Length/1MB,1)
        Write-Host "  [OK] $outputIso ($size MB)" -ForegroundColor Green
        LW "Built $suffix ISO: $outputIso ($size MB)"
        return $true
    }
    EL "Donor standalone: ISO build failed" "ERROR"
    Write-Host "  [!] ISO build failed. The target ISO's WIM has been modified." -ForegroundColor Yellow
    return $true
}

# =========================================== Donor Repair (6-pass) ===========================================
function Invoke-StandaloneDonorRepair {
    Write-Host "`n  Donor ISO Repair (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Runs up to 6 automated DISM repair passes on a target ISO" -ForegroundColor DarkGray
    Write-Host "  using a clean donor ISO as the repair source.`n" -ForegroundColor DarkGray
    Write-Host "  Each DISM pass may take several minutes -- be patient.`n" -ForegroundColor DarkGray

    $targetIso = Pick-File "Select target ISO (damaged/stripped)" "ISO files (*.iso)|*.iso"
    if (-not $targetIso) { return }
    $donorIso = Pick-File "Select donor ISO (clean repair source)" "ISO files (*.iso)|*.iso"
    if (-not $donorIso) { return }

    $tempWork = Join-Path $env:TEMP "isoRepair_$(Get-Random)"
    $targetCtx = Mount-TargetForRepair -isoPath $targetIso -workFolder $tempWork
    if (-not $targetCtx) { return }

    # Mount donor
    $donorWork = Join-Path $tempWork "donor"
    $donorCtx = Mount-TargetForRepair -isoPath $donorIso -workFolder $donorWork
    if (-not $donorCtx) {
        # Unmount target to avoid orphan mount
        dism /unmount-image /mountdir:$($targetCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    try {
        $targetMnt = $targetCtx.MountDir
        $donorMnt  = $donorCtx.MountDir

        # Quick version check
        $bs = (dism /image:$targetMnt /Get-Intl /English 2>&1 | Out-String)
        $bm = [regex]::Match($bs, "Image Version\s*:\s*(\d+\.\d+)\.(\d+)\.\d+")
        $tgtVer = if ($bm.Success) { $bm.Groups[1].Value } else { "0.0" }
        if ($tgtVer -in @("5.1","5.2","6.0","6.1")) {
            Write-Host "  [!] /RestoreHealth requires Windows 8+. Target: $tgtVer" -ForegroundColor Red
            return
        }
        Write-Host "  Target version: $tgtVer" -ForegroundColor DarkGray

        $rOK = $false

        # Pass 1: CBS reconciliation
        Write-Host "  [Pass 1/4] CBS reconciliation (/ResetBase)..." -ForegroundColor DarkGray
        dism /image:$targetMnt /Cleanup-Image /StartComponentCleanup /ResetBase 2>&1 | Out-Null
        $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
        if ($rc -match 'healthy|No component') {
            $rOK = $true
            Write-Host "  [REPAIRED] Pass 1 succeeded." -ForegroundColor Green
            LW "Standalone repair: /ResetBase"
        }

        # Pass 2: Donor + /LimitAccess
        if (-not $rOK) {
            Write-Host "  [Pass 2/4] RestoreHealth from donor + /LimitAccess..." -ForegroundColor DarkGray
            dism /image:$targetMnt /Cleanup-Image /RestoreHealth /Source:"$donorMnt\Windows" /LimitAccess 2>&1 | Out-Null
            $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
            if ($rc -match 'healthy|No component') {
                $rOK = $true
                Write-Host "  [REPAIRED] Pass 2 succeeded." -ForegroundColor Green
                LW "Standalone repair: donor /LimitAccess"
            }
        }

        # Pass 3: Donor + Windows Update
        if (-not $rOK) {
            Write-Host "  [Pass 3/4] RestoreHealth from donor + Windows Update..." -ForegroundColor DarkGray
            dism /image:$targetMnt /Cleanup-Image /RestoreHealth /Source:"$donorMnt\Windows" 2>&1 | Out-Null
            $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
            if ($rc -match 'healthy|No component') {
                $rOK = $true
                Write-Host "  [REPAIRED] Pass 3 succeeded." -ForegroundColor Green
                LW "Standalone repair: donor + WU"
            }
        }

        # Pass 4: Windows Update only
        if (-not $rOK) {
            Write-Host "  [Pass 4/4] RestoreHealth via Windows Update only..." -ForegroundColor DarkGray
            dism /image:$targetMnt /Cleanup-Image /RestoreHealth 2>&1 | Out-Null
            $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
            if ($rc -match 'healthy|No component') {
                $rOK = $true
                Write-Host "  [REPAIRED] Pass 4 succeeded." -ForegroundColor Green
                LW "Standalone repair: Windows Update"
            }
        }

        # Pass 5: Donor file recovery
        if (-not $rOK) {
            Write-Host "  [Pass 5/6] Donor file recovery (missing files)..." -ForegroundColor DarkGray
            $totalRecovered = 0
            $scanTargets = @(
                @{Name="Sysprep";  Src="Windows\System32\Sysprep"; Dst="Windows\System32\Sysprep"},
                @{Name="System32"; Src="Windows\System32";         Dst="Windows\System32"},
                @{Name="SysWOW64"; Src="Windows\SysWOW64";         Dst="Windows\SysWOW64"}
            )
            foreach ($rt in $scanTargets) {
                $donorDir  = "$donorMnt\$($rt.Src)"
                $targetDir = "$targetMnt\$($rt.Dst)"
                if (-not (Test-Path $donorDir)) { continue }
                if (-not (Test-Path $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
                $donorFiles = Get-ChildItem $donorDir -File -Recurse -ErrorAction SilentlyContinue
                $rtCount = 0
                foreach ($file in $donorFiles) {
                    $relPath = $file.FullName.Substring($donorDir.Length).TrimStart('\')
                    $dst = Join-Path $targetDir $relPath
                    if (-not (Test-Path $dst)) {
                        $dstParent = Split-Path $dst -Parent
                        if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                        try { Copy-Item $file.FullName $dst -Force -EA Stop; $rtCount++; $totalRecovered++ } catch { EL "File recovery copy failed: $_" "WARN" }
                    }
                }
                if ($rtCount -gt 0) { Write-Host "    [$($rt.Name)] Restored $rtCount missing file(s)" -ForegroundColor Green }
            }
            # WinSxS targeted recovery
            $donorSxS  = "$donorMnt\Windows\WinSxS"
            $targetSxS = "$targetMnt\Windows\WinSxS"
            if ((Test-Path $donorSxS) -and (Test-Path $targetSxS)) {
                $donorDirs = Get-ChildItem $donorSxS -Directory -EA SilentlyContinue | Select-Object -ExpandProperty Name
                $targetSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                Get-ChildItem $targetSxS -Directory -EA SilentlyContinue | ForEach-Object { $null = $targetSet.Add($_.Name) }
                $sxsCount = 0
                foreach ($d in $donorDirs) {
                    if (-not $targetSet.Contains($d)) {
                        try {
                            Copy-Item (Join-Path $donorSxS $d) (Join-Path $targetSxS $d) -Recurse -Force -EA Stop
                            $sxsCount++; $totalRecovered++
                        } catch { EL "WinSxS copy failed: $_" "WARN" }
                    }
                }
                if ($sxsCount -gt 0) { Write-Host "    [WinSxS] Restored $sxsCount missing dir(s)" -ForegroundColor Green }
            }
            Write-Host "  [Pass 5] Total recovered: $totalRecovered item(s)" -ForegroundColor Cyan
            if ($totalRecovered -gt 0) {
                dism /image:$targetMnt /Cleanup-Image /StartComponentCleanup /ResetBase 2>&1 | Out-Null
                $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                if ($rc -match 'healthy|No component') {
                    $rOK = $true
                    Write-Host "  [REPAIRED] CBS reconciliation after file recovery succeeded." -ForegroundColor Green
                }
            }
        }

        # Pass 6: Offline SFC
        Write-Host "  [Pass 6/6] Offline SFC..." -ForegroundColor DarkGray
        $sfcOut = & dism /image:$targetMnt /Cleanup-Image /ScanHealth /English 2>&1 | Out-String
        if ($sfcOut -match 'No component store corruption|component store is healthy') {
            Write-Host "  [SFC OK] No file corruption detected." -ForegroundColor Green
            if (-not $rOK) { $rOK = $true; LW "Image passes ScanHealth" }
        } elseif ($sfcOut -match 'component store corruption') {
            Write-Host "  [SFC] Corruption detected. Final RestoreHealth attempt..." -ForegroundColor Yellow
            dism /image:$targetMnt /Cleanup-Image /RestoreHealth /Source:"$donorMnt\Windows" 2>&1 | Out-Null
            $rc = dism /image:$targetMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
            if ($rc -match 'healthy|No component') { $rOK = $true; Write-Host "  [REPAIRED] Post-SFC." -ForegroundColor Green }
        }

        if ($rOK) {
            Write-Host "`n  [OK] Image repair completed successfully." -ForegroundColor Green
            Commit-AndRebuild $targetCtx $targetIso "repaired"
        } else {
            Write-Host "`n  [!] Image could not be fully repaired after 6 passes." -ForegroundColor Red
            Write-Host "      The ISO may still install; Windows Update/SFC may not work online." -ForegroundColor Yellow
            EL "Standalone repair: all 6 passes failed" "WARN"
        }
    } finally {
        # Cleanup donor first
        dism /unmount-image /mountdir:$($donorCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

# =========================================== WinRE Recovery ===========================================
function Invoke-StandaloneWinRERecovery {
    Write-Host "`n  WinRE Recovery (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Restores Windows Recovery Environment from a donor ISO.`n" -ForegroundColor DarkGray

    $targetIso = Pick-File "Select target ISO (stripped, missing WinRE)" "ISO files (*.iso)|*.iso"
    if (-not $targetIso) { return }
    $donorIso = Pick-File "Select donor ISO (WinRE source, same version)" "ISO files (*.iso)|*.iso"
    if (-not $donorIso) { return }

    $tempWork = Join-Path $env:TEMP "isoWinRE_$(Get-Random)"
    $targetCtx = Mount-TargetForRepair -isoPath $targetIso -workFolder $tempWork
    if (-not $targetCtx) { return }

    $donorWork = Join-Path $tempWork "donor"
    $donorCtx = Mount-TargetForRepair -isoPath $donorIso -workFolder $donorWork
    if (-not $donorCtx) {
        dism /unmount-image /mountdir:$($targetCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    try {
        $targetMnt = $targetCtx.MountDir
        $donorMnt  = $donorCtx.MountDir

        $donorWinRE   = "$donorMnt\Windows\System32\Recovery\Winre.wim"
        $donorReAgent = "$donorMnt\Windows\System32\Recovery\ReAgent.xml"
        if (-not (Test-Path $donorWinRE)) {
            Write-Host "  Winre.wim not found in standard location. Searching..." -ForegroundColor DarkGray
            $altWinRE = @(Get-ChildItem "$donorMnt\Windows\System32\Recovery\*.wim" -EA SilentlyContinue | Select-Object -First 1)
            if ($altWinRE) { $donorWinRE = $altWinRE.FullName }
        }

        $targetRecovery = "$targetMnt\Windows\System32\Recovery"
        if (-not (Test-Path $targetRecovery)) { New-Item -ItemType Directory -Path $targetRecovery -Force | Out-Null }
        $foundFiles = @()

        if (Test-Path $donorWinRE) {
            Write-Host "  Copying Winre.wim..." -ForegroundColor DarkGray
            Copy-Item $donorWinRE (Join-Path $targetRecovery "Winre.wim") -Force
            if (Test-Path "$targetRecovery\Winre.wim") {
                $foundFiles += "Winre.wim"
                $wimSize = [math]::Round((Get-Item "$targetRecovery\Winre.wim").Length/1MB,1)
                Write-Host "    [OK] Winre.wim ($wimSize MB)" -ForegroundColor Green
            }
        } else {
            Write-Host "  [!] No Winre.wim found in donor" -ForegroundColor Red
        }

        if (Test-Path $donorReAgent) {
            Copy-Item $donorReAgent (Join-Path $targetRecovery "ReAgent.xml") -Force
            if (Test-Path "$targetRecovery\ReAgent.xml") {
                $foundFiles += "ReAgent.xml"
                Write-Host "    [OK] ReAgent.xml restored" -ForegroundColor Green
            }
        }

        Get-ChildItem "$donorMnt\Windows\System32\Recovery" -EA SilentlyContinue | Where-Object { $_.Name -notin @('Winre.wim','ReAgent.xml') } | ForEach-Object {
            $dest = Join-Path $targetRecovery $_.Name
            Copy-Item $_.FullName $dest -Recurse -Force -EA SilentlyContinue
            if (Test-Path $dest) { $foundFiles += $_.Name }
        }

        # Registry configuration
        Write-Host "  Configuring WinRE registry..." -ForegroundColor DarkGray
        $regHives = @{}
        @(
            @{Hive="HKLM\zWR_S"; File="$targetMnt\Windows\System32\config\SOFTWARE"},
            @{Hive="HKLM\zWR_Y"; File="$targetMnt\Windows\System32\config\SYSTEM"}
        ) | ForEach-Object {
            if (Test-Path $_.File) {
                reg query $_.Hive 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    reg load $_.Hive $_.File 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { $regHives[$_.Hive] = $true }
                } else { $regHives[$_.Hive] = $true }
            }
        }
        if ($regHives["HKLM\zWR_Y"]) {
            reg add "HKLM\zWR_Y\ControlSet001\Control\Session Manager\Recovery" /v "WinREEnabled" /t REG_DWORD /d 1 /f 2>&1 | Out-Null
        }
        if ($regHives["HKLM\zWR_S"]) {
            reg add "HKLM\zWR_S\Microsoft\Windows\CurrentVersion\Policies\System" /v "DisableRecoveryAgent" /t REG_DWORD /d 0 /f 2>&1 | Out-Null
        }
        $regHives.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { reg unload $_.Name 2>&1 | Out-Null }

        if ($foundFiles.Count -gt 0 -and (Test-Path "$targetRecovery\Winre.wim")) {
            Write-Host "  [OK] WinRE restored ($($foundFiles.Count) files)" -ForegroundColor Green
            LW "Standalone WinRE recovery: $($foundFiles.Count) files"
            Commit-AndRebuild $targetCtx $targetIso "winre"
        } elseif ($foundFiles.Count -gt 0) {
            Write-Host "  [WARN] Partial restore - Winre.wim missing" -ForegroundColor Yellow
            Commit-AndRebuild $targetCtx $targetIso "winre_partial"
        } else {
            Write-Host "  [!] WinRE recovery failed" -ForegroundColor Red
        }
    } finally {
        dism /unmount-image /mountdir:$($donorCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

# =========================================== DLL Restore ===========================================
function Invoke-StandaloneDLLRestore {
    Write-Host "`n  Restore Missing DLLs from Donor (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Scans for DLLs present in donor but missing in target and copies them.`n" -ForegroundColor DarkGray

    $targetIso = Pick-File "Select target ISO (stripped, missing DLLs)" "ISO files (*.iso)|*.iso"
    if (-not $targetIso) { return }
    $donorIso = Pick-File "Select donor ISO (DLL source, same version)" "ISO files (*.iso)|*.iso"
    if (-not $donorIso) { return }

    $inclSysWOW = (Read-Host "  Include SysWOW64? [Y/N]").Trim().ToUpper() -eq 'Y'
    $inclSxS    = (Read-Host "  Include WinSxS?   [Y/N]").Trim().ToUpper() -eq 'Y'

    $tempWork = Join-Path $env:TEMP "isoDLL_$(Get-Random)"
    $targetCtx = Mount-TargetForRepair -isoPath $targetIso -workFolder $tempWork
    if (-not $targetCtx) { return }

    $donorWork = Join-Path $tempWork "donor"
    $donorCtx = Mount-TargetForRepair -isoPath $donorIso -workFolder $donorWork
    if (-not $donorCtx) {
        dism /unmount-image /mountdir:$($targetCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
        return
    }

    try {
        $targetMnt = $targetCtx.MountDir
        $donorMnt  = $donorCtx.MountDir

        $scanTargets = [System.Collections.Generic.List[hashtable]]::new()
        $scanTargets.Add(@{ Name = "System32";  Src = "Windows\System32";  Dst = "Windows\System32"  })
        if ($inclSysWOW) { $scanTargets.Add(@{ Name = "SysWOW64"; Src = "Windows\SysWOW64"; Dst = "Windows\SysWOW64" }) }
        if ($inclSxS)    { $scanTargets.Add(@{ Name = "WinSxS";   Src = "Windows\WinSxS";   Dst = "Windows\WinSxS"   }) }

        $grandTotal = 0
        foreach ($st in $scanTargets) {
            $donorDir  = "$donorMnt\$($st.Src)"
            $targetDir = "$targetMnt\$($st.Dst)"
            if (-not (Test-Path $donorDir)) { continue }
            Write-Host "  [$($st.Name)] Scanning for missing DLLs..." -ForegroundColor DarkGray
            $donorDlls = Get-ChildItem $donorDir -Filter "*.dll" -Recurse -File -ErrorAction SilentlyContinue
            $stCount = 0
            foreach ($dll in $donorDlls) {
                $relPath = $dll.FullName.Substring($donorDir.Length).TrimStart('\')
                $dst = Join-Path $targetDir $relPath
                if (-not (Test-Path $dst)) {
                    $dstParent = Split-Path $dst -Parent
                    if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                    try { Copy-Item $dll.FullName $dst -Force -EA Stop; $stCount++; $grandTotal++ } catch { EL "DLL copy failed [$($st.Name)]: $_" "WARN" }
                }
            }
            if ($stCount -gt 0) { Write-Host "  [$($st.Name)] Restored $stCount missing DLL(s)" -ForegroundColor Green }
            else                { Write-Host "  [$($st.Name)] No missing DLLs found" -ForegroundColor DarkGray }
        }

        if ($grandTotal -gt 0) {
            Write-Host "`n  [OK] Total DLLs restored: $grandTotal" -ForegroundColor Green
            LW "Standalone DLL restore: $grandTotal DLLs"
        } else {
            Write-Host "`n  [OK] No missing DLLs found." -ForegroundColor DarkGray
        }

        Commit-AndRebuild $targetCtx $targetIso "dll"
    } finally {
        dism /unmount-image /mountdir:$($donorCtx.MountDir) /discard 2>&1 | Out-Null
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

# =========================================== WinPE & Boot Recovery ===========================================
function Invoke-StandaloneWinPERecovery {
    Write-Host "`n  WinPE & Boot Recovery (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Recovers missing boot files from a donor ISO.`n" -ForegroundColor DarkGray

    $targetIso = Pick-File "Select target ISO (missing boot files)" "ISO files (*.iso)|*.iso"
    if (-not $targetIso) { return }
    $donorIso = Pick-File "Select donor ISO (boot source, same version)" "ISO files (*.iso)|*.iso"
    if (-not $donorIso) { return }

    $tempWork = Join-Path $env:TEMP "isoWinPE_$(Get-Random)"
    New-Item -ItemType Directory -Path $tempWork -Force | Out-Null

    # Extract target ISO
    $targetDir = Join-Path $tempWork "iso"
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    Write-Host "  Extracting target ISO..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $targetIso -PassThru
    if (-not $m) { Write-Host "  [!] Failed to mount target ISO" -ForegroundColor Red; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "  [!] Failed to get drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $targetIso | Out-Null; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    & robocopy.exe "${d}:\" $targetDir /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $targetIso | Out-Null

    Get-ChildItem $targetDir -Recurse -EA SilentlyContinue | ForEach-Object {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null

    # Extract donor ISO
    $donorDir = Join-Path $tempWork "donor"
    New-Item -ItemType Directory -Path $donorDir -Force | Out-Null
    Write-Host "  Extracting donor ISO..." -ForegroundColor DarkGray
    $m2 = Mount-DiskImage -ImagePath $donorIso -PassThru
    if (-not $m2) { Write-Host "  [!] Failed to mount donor ISO" -ForegroundColor Red; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    $d2 = $null
    for ($i=0; $i -lt 5; $i++) { $d2 = ($m2 | Get-Volume).DriveLetter; if ($d2) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d2) { Write-Host "  [!] Failed to get donor drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $donorIso | Out-Null; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    & robocopy.exe "${d2}:\" $donorDir /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $donorIso | Out-Null

    try {
        Write-Host "  Checking and recovering boot files..." -ForegroundColor Cyan
        $recovered = @()
        $bootFiles = @(
            @{File="boot\etfsboot.com"; Desc="BIOS boot sector"},
            @{File="efi\Microsoft\boot\efisys.bin"; Desc="EFI boot image"},
            @{File="boot\boot.sdi"; Desc="Boot SDI"},
            @{File="boot\bootfix.bin"; Desc="Boot fix"},
            @{File="sources\boot.wim"; Desc="WinPE boot image"},
            @{File="bootmgr"; Desc="BIOS boot manager"},
            @{File="bootmgr.efi"; Desc="EFI boot manager"},
            @{File="efi\boot\bootx64.efi"; Desc="x64 EFI loader"},
            @{File="efi\boot\bootia32.efi"; Desc="IA32 EFI loader"},
            @{File="Boot\BCD"; Desc="Boot Configuration Data"},
            @{File="efi\Microsoft\Boot\BCD"; Desc="EFI Boot Configuration Data"}
        )
        foreach ($bf in $bootFiles) {
            $targetFile = Join-Path $targetDir $bf.File
            $donorFile  = Join-Path $donorDir  $bf.File
            if (-not (Test-Path $targetFile) -and (Test-Path $donorFile)) {
                $parent = Split-Path $targetFile -Parent
                if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                Copy-Item $donorFile $targetFile -Force -EA SilentlyContinue
                if (Test-Path $targetFile) {
                    $recovered += $bf.File
                    Write-Host "    [OK] $($bf.File) - $($bf.Desc)" -ForegroundColor Green
                }
            }
        }

        if ($recovered.Count -gt 0) {
            Write-Host "`n  [OK] Recovered $($recovered.Count) boot file(s)" -ForegroundColor Green
            LW "Standalone WinPE recovery: $($recovered.Count) files"
        } else {
            Write-Host "`n  [OK] No missing boot files found." -ForegroundColor DarkGray
        }

        # Rebuild ISO
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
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
                $outName = [System.IO.Path]::GetFileNameWithoutExtension($targetIso)
                $outputIso = Join-Path (Split-Path $targetIso -Parent) "${outName}_boot.iso"
                $efs = Join-Path $targetDir "boot\etfsboot.com"
                $efy = Join-Path $targetDir "efi\Microsoft\boot\efisys.bin"
                $bootData = ""
                $label = if ($outName.Length -gt 32) { $outName.Substring(0,32) } else { $outName }
                if ((Test-Path $efs) -and (Test-Path $efy)) {
                    $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
                } elseif (Test-Path $efs) {
                    $bootData = "-bootdata:1#p0,e,b$efs"
                }
                Write-Host "  Building ISO..." -ForegroundColor DarkGray
                $oscOpts = @('-m','-o','-h','-u2', "-l$label", $targetDir, $outputIso)
                if ($bootData) { $oscOpts = @($bootData) + $oscOpts }
                & $od @oscOpts 2>&1 | Out-Null
                if (Test-Path $outputIso) {
                    $size = [math]::Round((Get-Item $outputIso).Length/1MB,1)
                    Write-Host "  [OK] $outputIso ($size MB)" -ForegroundColor Green
                    LW "Built boot-recovered ISO: $outputIso ($size MB)"
                } else {
                    Write-Host "  [!] ISO build failed." -ForegroundColor Yellow
                }
            } else {
                Write-Host "  [!] oscdimg not found. Target ISO has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}
