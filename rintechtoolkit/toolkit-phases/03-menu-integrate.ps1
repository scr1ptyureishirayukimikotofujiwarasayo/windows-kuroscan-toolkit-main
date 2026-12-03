. "$PSScriptRoot\tools\06f-driver-export.ps1"

function Menu-Integrate {
    while ($true) {
        if (-not $imageMounted) { Write-Host "Mount an image first (Source menu)." -ForegroundColor Yellow; return }
        if (-not $isWIM) { Write-Host "Cannot service non-WIM ISOs. Use nLite for XP/2003." -ForegroundColor Yellow; return }
        $c = Show-Menu "Integrate" @("Windows Updates (.msu/.cab)","Device Drivers (from folder)","Export current system drivers to ISO","NET Framework 3.5","Registry file (.reg)","Start Menu layout (.xml)","Enable Windows features","Disable Windows features","Language Packs (.cab)","Export drivers from another ISO")
        switch ($c) {
            "1" {
                $f = Pick-Folder "Select updates folder"
                if ($f) {
                    $files = @(Get-ChildItem -Path "$f\*" -Include *.msu,*.cab -Recurse -EA SilentlyContinue)
                    $total = $files.Count; $cur = 0; $ok = 0
                    Write-Host "Integrating $total updates..." -ForegroundColor DarkGray
                    foreach ($uf in $files) {
                        $cur++
                        Write-Host "  [$cur/$total] $(Split-Path $uf -Leaf)" -ForegroundColor DarkGray
                        dism "/image:$mountDir" /Add-Package "/PackagePath:$($uf.FullName)" /NoRestart 2>&1 | Out-Null
                        if ($LASTEXITCODE -ne 0) { EL "Update failed: $($uf.Name)" "WARN" } else { $ok++ }
                    }
                    Write-Host "[OK] $ok/$total integrated" -ForegroundColor Green
                    # Boot.wim servicing
                    $bootWim = Join-Path $destDir "sources\boot.wim"
                    if (Test-Path $bootWim) {
                        $bw = Read-Host "  Also apply these updates to boot.wim (Windows Setup)? [y/N]"
                        if ($bw -match '^[yY](es)?$') {
                            $bootMnt = "$script:workRoot\boot_mount"
                            New-Item -ItemType Directory -Path $bootMnt -Force | Out-Null
                            $bootIdx = 2
                            $bInfo = & dism /get-wiminfo "/wimfile:$bootWim" /english 2>&1 | Out-String
                            $idxMatch = [regex]::Matches($bInfo, 'Index\s*:\s*(\d+)')
                            if ($idxMatch.Count -gt 1) { $bootIdx = [int]$idxMatch[$idxMatch.Count - 1].Groups[1].Value }
                            dism /mount-image "/imagefile:$bootWim" "/index:$bootIdx" "/mountdir:$bootMnt" 2>&1 | Out-Null
                            if ($LASTEXITCODE -eq 0 -and (Test-Path "$bootMnt\Windows")) {
                                $bOk = 0
                                foreach ($uf in $files) {
                                    dism "/image:$bootMnt" /Add-Package "/PackagePath:$($uf.FullName)" /NoRestart 2>&1 | Out-Null
                                    if ($LASTEXITCODE -eq 0) { $bOk++ }
                                }
                                dism /unmount-image "/mountdir:$bootMnt" /commit 2>&1 | Out-Null
                                Write-Host "  [OK] $bOk/$total updates applied to boot.wim (index $bootIdx)" -ForegroundColor Green
                            } else { Write-Host "  [!] Failed to mount boot.wim" -ForegroundColor Red; dism /unmount-image "/mountdir:$bootMnt" /discard 2>&1 | Out-Null }
                            Remove-Item $bootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
                        }
                    }
                }
            }
            "2" {
                $f = Pick-Folder "Select drivers folder"
                if ($f) {
                    Write-Host "Adding drivers..." -ForegroundColor DarkGray
                    dism "/image:$mountDir" /Add-Driver "/driver:$f" /recurse /ForceUnsigned 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { EL "Driver integration failed (exit: $LASTEXITCODE)" "WARN" }
                    Write-Host "[OK] Drivers integrated" -ForegroundColor Green
                    $bootWim = Join-Path $destDir "sources\boot.wim"
                    if (Test-Path $bootWim) {
                        $bw = Read-Host "  Also apply these drivers to boot.wim (Windows Setup)? [y/N]"
                        if ($bw -match '^[yY](es)?$') {
                            $bootMnt = "$script:workRoot\boot_mount"
                            New-Item -ItemType Directory -Path $bootMnt -Force | Out-Null
                            $bootIdx = 2
                            $bInfo = & dism /get-wiminfo "/wimfile:$bootWim" /english 2>&1 | Out-String
                            $idxMatch = [regex]::Matches($bInfo, 'Index\s*:\s*(\d+)')
                            if ($idxMatch.Count -gt 1) { $bootIdx = [int]$idxMatch[$idxMatch.Count - 1].Groups[1].Value }
                            dism /mount-image "/imagefile:$bootWim" "/index:$bootIdx" "/mountdir:$bootMnt" 2>&1 | Out-Null
                            if ($LASTEXITCODE -eq 0 -and (Test-Path "$bootMnt\Windows")) {
                                dism "/image:$bootMnt" /Add-Driver "/driver:$f" /recurse /ForceUnsigned 2>&1 | Out-Null
                                dism /unmount-image "/mountdir:$bootMnt" /commit 2>&1 | Out-Null
                                Write-Host "  [OK] Drivers applied to boot.wim (index $bootIdx)" -ForegroundColor Green
                            } else { Write-Host "  [!] Failed to mount boot.wim" -ForegroundColor Red; dism /unmount-image "/mountdir:$bootMnt" /discard 2>&1 | Out-Null }
                            Remove-Item $bootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
                        }
                    }
                }
            }
            "3" {
                Write-Host "Exporting current system drivers..." -ForegroundColor Cyan
                $drvExport = "$script:workRoot\drivers_export"
                if (Test-Path $drvExport) {
                    $old = Read-Host "  Previous export exists at $drvExport. Delete and re-export? [Y/N]"
                    if ($old -notmatch '^[yY](es)?$') { continue }
                    Remove-Item $drvExport -Recurse -Force -EA SilentlyContinue | Out-Null
                }
                New-Item -ItemType Directory -Path $drvExport -Force | Out-Null
                Write-Host "  Running DISM /Export-Driver (this may take a minute)..." -ForegroundColor DarkGray
                dism /online /Export-Driver /Destination:"$drvExport" 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { Write-Host "  [!] Driver export failed (this requires Windows 8.1+)" -ForegroundColor Yellow; EL "Export-Driver failed exit: $LASTEXITCODE" "WARN" }
                $drvCount = (Get-ChildItem $drvExport -Directory -EA SilentlyContinue).Count
                if ($drvCount -gt 0) {
                    Write-Host "  Exported $drvCount driver packages. Adding to ISO..." -ForegroundColor Green
                    dism "/image:$mountDir" /Add-Driver "/driver:$drvExport" /recurse /ForceUnsigned 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { EL "Add-Driver failed exit: $LASTEXITCODE" "WARN" }
                    Write-Host "  [OK] $drvCount system driver packages integrated" -ForegroundColor Green
                    LW "Integrated $drvCount drivers from current system"
                } else {
                    Write-Host "  [!] No third-party drivers found on this system" -ForegroundColor Yellow
                }
                Remove-Item $drvExport -Recurse -Force -EA SilentlyContinue | Out-Null
            }
            "4" {
                Write-Host "Enabling .NET 3.5..." -ForegroundColor DarkGray
                $sx = "$mountDir\Windows\WinSxS"
                if (Test-Path (Join-Path $destDir "sources\sxs")) { $sx = Join-Path $destDir "sources\sxs" }
                if (-not (Test-Path $sx)) {
                    Write-Host "[!] .NET 3.5 source path not found: $sx" -ForegroundColor Red
                    EL ".NET 3.5 source path not found: $sx" "ERROR"
                    continue
                }
                dism "/image:$mountDir" /Enable-Feature /FeatureName:NetFx3 /All "/Source:$sx" /LimitAccess 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { EL ".NET 3.5 enable failed" "WARN" } else { Write-Host "[OK] .NET 3.5 integrated" -ForegroundColor Green }
            }
            "5" {
                $f = Pick-File "Select .reg file" "Registry files (*.reg)|*.reg"
                if ($f) {
                    Write-Host "Loading registry hives & importing..." -ForegroundColor DarkGray
                    # Load hives (skip if already loaded)
                    $hives = @(
                        @{Hive="HKLM\zT_S"; File="$mountDir\Windows\System32\config\SOFTWARE"},
                        @{Hive="HKLM\zT_Y"; File="$mountDir\Windows\System32\config\SYSTEM"},
                        @{Hive="HKLM\zT_U"; File="$mountDir\Users\Default\ntuser.dat"}
                    )
                    $loaded = @()
                    try {
                        foreach ($h in $hives) {
                            if (Test-Path $h.File) {
                                reg query $h.Hive 2>$null | Out-Null
                                if ($LASTEXITCODE -eq 0) {
                                    Write-Host "  [!] $($h.Hive) already loaded (will skip)" -ForegroundColor Yellow
                                } else {
                                    reg load $h.Hive $h.File 2>&1 | Out-Null
                                    if ($LASTEXITCODE -eq 0) { $loaded += $h.Hive }
                                    else { EL "Failed to load $($h.Hive)" "WARN" }
                                }
                            }
                        }
                        $tmpReg = "$env:TEMP\toolkit_import.reg"
                        $content = Get-Content $f -Raw
                        # Remap registry paths to loaded offline hives.
                        # HKEY_CURRENT_USER entries are remapped to zT_U (Default user) so they apply to new profiles.
                        $content = $content -replace 'HKEY_LOCAL_MACHINE\\SOFTWARE\\(.+)', 'HKEY_LOCAL_MACHINE\zT_S\$1'
                        $content = $content -replace 'HKEY_LOCAL_MACHINE\\SYSTEM\\(.+)', 'HKEY_LOCAL_MACHINE\zT_Y\$1'
                        $content = $content -replace 'HKEY_USERS\\.DEFAULT', 'HKEY_LOCAL_MACHINE\zT_U'
                        $content = $content -replace 'HKEY_CURRENT_USER\\(.+)', 'HKEY_LOCAL_MACHINE\zT_U\$1'
                        $content | Out-File $tmpReg -Encoding Unicode
                        reg import $tmpReg 2>&1 | Out-Null
                        if ($LASTEXITCODE -ne 0) { EL "Registry import failed" "WARN" }
                        Remove-Item $tmpReg -Force -EA SilentlyContinue
                    }
                    finally {
                        foreach ($h in $loaded) { reg unload $h 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { EL "Failed to unload $h" "WARN" } }
                    }
                    Write-Host "[OK] Registry imported" -ForegroundColor Green
                }
            }
            "6" {
                $f = Pick-File "Select LayoutModification.xml" "XML files (*.xml)|*.xml"
                if ($f) {
                    $ld = "$mountDir\Users\Default\AppData\Local\Microsoft\Windows\Shell"
                    if (-not (Test-Path $ld)) { New-Item -ItemType Directory -Path $ld -Force | Out-Null }
                    Copy-Item $f (Join-Path $ld "LayoutModification.xml") -Force
                    Write-Host "[OK] Start layout imported" -ForegroundColor Green
                }
            }
            "7" {
                Write-Host "  Querying available features..." -ForegroundColor DarkGray
                $allFeats = Get-FeatureList $mountDir
                $disabledFeats = $allFeats | Where-Object { $_.State -notmatch 'Enabled' }
                if ($disabledFeats.Count -eq 0) { Write-Host "  No disabled features found." -ForegroundColor Yellow; continue }
                $result = Invoke-InteractiveSelector -title "Select Features to Enable" -items @($disabledFeats) -itemLabelProperty "Name" -pageSize 12
                $rc = 0
                $result.Selected.GetEnumerator() | ? { $_.Value } | % {
                    $fn = $result.Items[$_.Key].Name
                    Write-Host "  Enabling: $fn" -ForegroundColor DarkGray
                    dism "/image:$mountDir" /Enable-Feature /FeatureName:$fn /All 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { Write-Host "    [OK] $fn" -ForegroundColor Green; $rc++ }
                    else { Write-Host "    [!] $fn failed" -ForegroundColor Red; EL "Enable-Feature $fn failed (exit: $LASTEXITCODE)" "WARN" }
                }
                if ($rc -gt 0) { Write-Host "[OK] Enabled $rc feature(s)" -ForegroundColor Green }
                else { Write-Host "  No features selected." -ForegroundColor DarkGray }
            }
            "8" {
                Write-Host "  Querying available features..." -ForegroundColor DarkGray
                $allFeats = Get-FeatureList $mountDir
                $enabledFeats = $allFeats | Where-Object { $_.State -match 'Enabled' }
                if ($enabledFeats.Count -eq 0) { Write-Host "  No enabled features found." -ForegroundColor Yellow; continue }
                Write-Host "[!] /Disable-Feature /Remove permanently deletes feature files from the ISO." -ForegroundColor Yellow
                Write-Host "[!] Removed features require a donor ISO to restore later." -ForegroundColor Yellow
                $confirm = Read-Host "  Continue? [y/N]"
                if ($confirm -notmatch '^[yY](es)?$') { continue }
                $result = Invoke-InteractiveSelector -title "Select Features to Disable (REMOVE)" -items @($enabledFeats) -itemLabelProperty "Name" -pageSize 12
                $rc = 0; $ec = 0
                $result.Selected.GetEnumerator() | ? { $_.Value } | % {
                    $fn = $result.Items[$_.Key].Name
                    Write-Host "  Disabling: $fn" -ForegroundColor DarkGray
                    dism "/image:$mountDir" /Disable-Feature /FeatureName:$fn /Remove 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { Write-Host "    [OK] $fn" -ForegroundColor Green; $rc++ }
                    else { Write-Host "    [!] $fn failed" -ForegroundColor Red; EL "Disable-Feature $fn failed (exit: $LASTEXITCODE)" "WARN"; $ec++ }
                }
                if ($rc -gt 0) { Write-Host "[OK] Disabled $rc feature(s)" -ForegroundColor Green }
                if ($ec -gt 0) { Write-Host "[!] $ec feature(s) failed (check ErrorLogs)" -ForegroundColor Yellow }
                if ($rc -eq 0 -and $ec -eq 0) { Write-Host "  No features selected." -ForegroundColor DarkGray }
            }
            "9" {
                Write-Host "  Language Pack Integration (.cab files)" -ForegroundColor Cyan
                Write-Host "  Supported: .cab language packs, language feature packs, FOD packs" -ForegroundColor DarkGray
                $f = Pick-Folder "Select language packs folder (.cab files)"
                if ($f) {
                    $lps = @(Get-ChildItem -Path "$f\*" -Include *.cab -Recurse -EA SilentlyContinue)
                    $total = $lps.Count; $cur = 0; $ok = 0
                    Write-Host "  Integrating $total language pack(s)..." -ForegroundColor DarkGray
                    foreach ($lp in $lps) {
                        $cur++
                        Write-Host "  [$cur/$total] $(Split-Path $lp -Leaf)" -ForegroundColor DarkGray
                        dism "/image:$mountDir" /Add-Package "/PackagePath:$($lp.FullName)" /NoRestart 2>&1 | Out-Null
                        if ($LASTEXITCODE -eq 0) { $ok++ } else { EL "Language pack failed: $($lp.Name)" "WARN" }
                    }
                    Write-Host "[OK] $ok/$total language packs integrated" -ForegroundColor Green
                }
            }
            "10" {
                Invoke-DriverExportIntegrate
            }
            "B" { return }
        }
    }
}
