# tools/06d-donor-recover.ps1 — Recover WinRE from donor (tool 11) and recover WinPE & Boot from donor (tool 12)

function Invoke-ToolDonorRecover {
    param([string]$c)
    switch ($c) {
        "11" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            if (-not $isWIM) { Write-Host "Cannot service non-WIM ISOs." -ForegroundColor Yellow; return }
            Write-Host "  WinRE Recovery Tool" -ForegroundColor Cyan
            Write-Host "  Use a donor ISO (same Windows version/edition) to restore WinRE" -ForegroundColor DarkGray
            Write-Host "  onto a stripped image that had Recovery Environment removed.`n" -ForegroundColor DarkGray
            $df = Pick-File "Select donor ISO (WinRE source)" "ISO files (*.iso)|*.iso"
            if ($df) {
                $dw = "$script:workRoot\winre_donor"
                if (Mount-DonorISO -isoPath $df -workFolder $dw) {
                    $dwim = Get-DonorWim $dw
                    if ($dwim) {
                        if (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount") {
                            # Locate WinRE in donor
                            $donorWinRE = "$dw\mount\Windows\System32\Recovery\Winre.wim"
                            $donorReAgent = "$dw\mount\Windows\System32\Recovery\ReAgent.xml"
                            if ($build -ge 10240) {
                                if (-not (Test-Path $donorWinRE)) {
                                    Write-Host "  [!] Winre.wim not found in donor\System32\Recovery" -ForegroundColor Yellow
                                    Write-Host "  Searching donor for WinRE in alternate locations..." -ForegroundColor DarkGray
                                    $altWinRE = @(Get-ChildItem "$dw\mount\Windows\System32\Recovery\*.wim" -EA SilentlyContinue | Select-Object -First 1)
                                    if ($altWinRE) { $donorWinRE = $altWinRE.FullName }
                                }
                            }
                            $foundFiles = @()
                            # --- Recreate Recovery directory structure ---
                            $targetRecovery = "$mountDir\Windows\System32\Recovery"
                            if (-not (Test-Path $targetRecovery)) { New-Item -ItemType Directory -Path $targetRecovery -Force | Out-Null }
                            # --- Copy Winre.wim ---
                            if (Test-Path $donorWinRE) {
                                Write-Host "  Copying Winre.wim..." -ForegroundColor DarkGray
                                Copy-Item $donorWinRE (Join-Path $targetRecovery "Winre.wim") -Force
                                if (Test-Path "$targetRecovery\Winre.wim") {
                                    $foundFiles += "Winre.wim"
                                    Write-Host "    [OK] Winre.wim restored ($([math]::Round((Get-Item "$targetRecovery\Winre.wim").Length/1MB,1)) MB)" -ForegroundColor Green
                                } else { Write-Host "    [!] Winre.wim copy failed" -ForegroundColor Red }
                            } else {
                                Write-Host "  [!] No Winre.wim found in donor at any location" -ForegroundColor Red
                            }
                            # --- Copy ReAgent.xml if present ---
                            if (Test-Path $donorReAgent) {
                                Write-Host "  Copying ReAgent.xml..." -ForegroundColor DarkGray
                                Copy-Item $donorReAgent (Join-Path $targetRecovery "ReAgent.xml") -Force
                                if (Test-Path "$targetRecovery\ReAgent.xml") {
                                    $foundFiles += "ReAgent.xml"
                                    Write-Host "    [OK] ReAgent.xml restored" -ForegroundColor Green
                                }
                            }
                            # --- Copy any additional Recovery scripts/tools ---
                            Get-ChildItem "$dw\mount\Windows\System32\Recovery" -EA SilentlyContinue | ? { $_.Name -notin @('Winre.wim','ReAgent.xml') } | % {
                                $dest = Join-Path $targetRecovery $_.Name
                                Copy-Item $_.FullName $dest -Recurse -Force -EA SilentlyContinue
                                if (Test-Path $dest) { $foundFiles += $_.Name }
                            }
                            # --- Restore WinRE registry configuration ---
                            Write-Host "  Configuring WinRE registry..." -ForegroundColor DarkGray
                            $regHives = @{}
                            @(
                                @{Hive="HKLM\zWR_S"; File="$mountDir\Windows\System32\config\SOFTWARE"},
                                @{Hive="HKLM\zWR_Y"; File="$mountDir\Windows\System32\config\SYSTEM"}
                            ) | % {
                                if (Test-Path $_.File) {
                                    reg query $_.Hive 2>$null | Out-Null
                                    if ($LASTEXITCODE -ne 0) {
                                        reg load $_.Hive $_.File 2>&1 | Out-Null
                                        if ($LASTEXITCODE -eq 0) { $regHives[$_.Hive] = $true }
                                        else { EL "WinRE reg load failed: $($_.Hive)" "WARN" }
                                    } else { $regHives[$_.Hive] = $true }
                                }
                            }
                            # Re-enable WinRE key
                            if ($regHives["HKLM\zWR_Y"]) {
                                reg add "HKLM\zWR_Y\ControlSet001\Control\Session Manager\Recovery" /v "WinREEnabled" /t REG_DWORD /d 1 /f 2>&1 | Out-Null
                                Write-Host "    [OK] WinRE re-enabled in SYSTEM registry" -ForegroundColor Green
                            }
                            # Set ReAgent.xml path
                            if ($regHives["HKLM\zWR_S"]) {
                                $recKey = "HKLM\zWR_S\Microsoft\Windows\CurrentVersion\Policies\System"
                                reg add $recKey /v "DisableRecoveryAgent" /t REG_DWORD /d 0 /f 2>&1 | Out-Null
                                Write-Host "    [OK] Recovery agent policy enabled" -ForegroundColor Green
                            }
                            # Unload registry hives
                            $regHives.GetEnumerator() | ? { $_.Value } | % { reg unload $_.Name 2>&1 | Out-Null }
                            # --- Report ---
                            if ($foundFiles.Count -gt 0 -and (Test-Path "$targetRecovery\Winre.wim")) {
                                Write-Host "`n  [OK] WinRE successfully restored ($($foundFiles.Count) files)" -ForegroundColor Green
                                LW "WinRE recovered from donor ISO ($($foundFiles.Count) files): $($foundFiles -join ', ')"
                            } elseif ($foundFiles.Count -gt 0) {
                                Write-Host "`n  [WARN] Partial restore - Winre.wim missing, but $($foundFiles.Count) files copied" -ForegroundColor Yellow
                                EL "WinRE partial restore: Winre.wim not found, copied $($foundFiles.Count) files" "WARN"
                            } else {
                                Write-Host "`n  [!] WinRE recovery failed - no files could be restored" -ForegroundColor Red
                                EL "WinRE recovery failed: no files found in donor" "ERROR"
                            }
                            Unmount-DonorWim -mountDir "$dw\mount"
                        } else { Write-Host "  [!] Failed to mount donor WIM" -ForegroundColor Red }
                    } else { Write-Host "  [!] No install.wim/install.esd found in donor ISO" -ForegroundColor Red }
                    Cleanup-Donor -workFolder $dw
                }
            }
        }
        "12" {
            if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
            Write-Host "  WinPE & Boot Recovery Tool" -ForegroundColor Cyan
            Write-Host "  Recovers missing boot files, repairs boot.wim, and rebuilds BCD from a donor ISO.`n" -ForegroundColor DarkGray
            $df = Pick-File "Select donor ISO (boot files source)" "ISO files (*.iso)|*.iso"
            if ($df) {
                $dw = "$script:workRoot\boot_donor"
                if (Mount-DonorISO -isoPath $df -workFolder $dw) {
                    $recovered = @()
                    $donorMissing = @()
                    # --- 1. Recover missing boot files from donor ---
                    Write-Host "  Scanning boot files..." -ForegroundColor Cyan
                    $bootFiles = @(
                        @{Src="bootmgr"; Dst="bootmgr"; Desc="BIOS Boot Manager"},
                        @{Src="bootmgr.efi"; Dst="bootmgr.efi"; Desc="EFI Boot Manager"},
                        @{Src="boot\bcd"; Dst="boot\bcd"; Desc="BCD store"},
                        @{Src="boot\boot.sdi"; Dst="boot\boot.sdi"; Desc="Boot SDI"},
                        @{Src="boot\etfsboot.com"; Dst="boot\etfsboot.com"; Desc="BIOS boot sector"},
                        @{Src="efi\microsoft\boot\efisys.bin"; Dst="efi\microsoft\boot\efisys.bin"; Desc="EFI boot image"},
                        @{Src="sources\boot.wim"; Dst="sources\boot.wim"; Desc="WinPE boot WIM"}
                    )
                    foreach ($bf in $bootFiles) {
                        $donorSrc = "$dw\iso\$($bf.Src)"
                        $targetDst = "$destDir\$($bf.Dst)"
                        if (-not (Test-Path $targetDst)) {
                            if (Test-Path $donorSrc) {
                                $parent = Split-Path $targetDst -Parent
                                if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                                Copy-Item $donorSrc $targetDst -Force
                                if (Test-Path $targetDst) {
                                    $recovered += $bf.Desc
                                    Write-Host "    [OK] Restored: $($bf.Desc)" -ForegroundColor Green
                                }
                            } else {
                                $donorMissing += $bf.Desc
                                Write-Host "    [!] Not found in donor: $($bf.Desc)" -ForegroundColor Red
                            }
                        } else {
                            Write-Host "    [.] Present: $($bf.Desc)" -ForegroundColor DarkGray
                        }
                    }
                    # --- 2. boot.wim health check & repair ---
                    $targetBootWim = "$destDir\sources\boot.wim"
                    $donorBootWim = "$dw\iso\sources\boot.wim"
                    if (Test-Path $targetBootWim) {
                        Write-Host "`n  Checking boot.wim health..." -ForegroundColor Cyan
                        $bootMnt = "$dw\boot_mount_target"
                        New-Item -ItemType Directory -Path $bootMnt -Force | Out-Null
                        # Determine Setup index (usually the last one)
                        $bootIdx = 2
                        $bootInfo = & dism /get-wiminfo /wimfile:$targetBootWim /english 2>&1 | Out-String
                        $idxMatches = [regex]::Matches($bootInfo, 'Index\s*:\s*(\d+)')
                        if ($idxMatches.Count -gt 1) {
                            $bootIdx = [int]$idxMatches[$idxMatches.Count - 1].Groups[1].Value
                        }
                        dism /mount-image /imagefile:$targetBootWim /index:$bootIdx /mountdir:$bootMnt 2>&1 | Out-Null
                        if ($LASTEXITCODE -eq 0 -and (Test-Path "$bootMnt\Windows")) {
                            $bh = dism /image:$bootMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                            Write-Host "    boot.wim (index $bootIdx): $(($bh -split '\n')[0].Trim())" -ForegroundColor DarkGray
                            if ($bh -match 'healthy|No component') {
                                Write-Host "    [OK] boot.wim component store healthy" -ForegroundColor Green
                            } else {
                                Write-Host "    [WARN] boot.wim needs repair - attempting..." -ForegroundColor Yellow
                                # Mount donor boot.wim as repair source, or use donor install.wim
                                $bootRepairSrc = $null
                                $donorBootMnt = "$dw\donor_boot_mount"
                                if (Test-Path $donorBootWim) {
                                    New-Item -ItemType Directory -Path $donorBootMnt -Force | Out-Null
                                    $donorBootInfo = & dism /get-wiminfo /wimfile:$donorBootWim /english 2>&1 | Out-String
                                    $donorBootIdx = $bootIdx
                                    $donorIdxMatches = [regex]::Matches($donorBootInfo, 'Index\s*:\s*(\d+)')
                                    if ($donorIdxMatches.Count -gt 0) {
                                        # Clamp to the highest index actually present in the donor boot.wim.
                                        # Comparing against .Count is wrong -- Count is the number of regex
                                        # matches, not the highest index value. Use the last matched value.
                                        $donorMaxIdx = [int]$donorIdxMatches[$donorIdxMatches.Count - 1].Groups[1].Value
                                        if ($bootIdx -gt $donorMaxIdx) { $donorBootIdx = $donorMaxIdx }
                                    }
                                    dism /mount-image /imagefile:$donorBootWim /index:$donorBootIdx /mountdir:$donorBootMnt /readonly 2>&1 | Out-Null
                                    if (Test-Path "$donorBootMnt\Windows") { $bootRepairSrc = "$donorBootMnt\Windows" }
                                }
                                if ($bootRepairSrc) {
                                    dism /image:$bootMnt /Cleanup-Image /RestoreHealth /Source:$bootRepairSrc /LimitAccess 2>&1 | Out-Null
                                    $bh2 = dism /image:$bootMnt /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                    if ($bh2 -match 'healthy|No component') {
                                        Write-Host "    [REPAIRED] boot.wim restored" -ForegroundColor Green
                                        $recovered += "boot.wim component store"
                                    } else {
                                        Write-Host "    [!] boot.wim repair failed — replacing from donor" -ForegroundColor Yellow
                                        dism /unmount-image /mountdir:$bootMnt /discard 2>&1 | Out-Null
                                        if (Test-Path $donorBootWim) {
                                            Copy-Item $donorBootWim $targetBootWim -Force
                                            Write-Host "    [OK] boot.wim replaced from donor" -ForegroundColor Green
                                            $recovered += "boot.wim (replaced)"
                                        }
                                        $bootMnt = $null
                                    }
                                    if ($bootRepairSrc -eq "$donorBootMnt\Windows") {
                                        dism /unmount-image /mountdir:$donorBootMnt /discard 2>&1 | Out-Null
                                        Remove-Item $donorBootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
                                    }
                                } else {
                                    Write-Host "    [!] No repair source available for boot.wim" -ForegroundColor Yellow
                                }
                            }
                            if ($bootMnt) {
                                $stillMnt = (& dism /Get-MountedImageInfo /English 2>&1 | Out-String) -match [regex]::Escape($bootMnt)
                                if ($stillMnt) { dism /unmount-image /mountdir:$bootMnt /commit 2>&1 | Out-Null }
                            }
                        } else {
                            Write-Host "    [!] Cannot mount boot.wim — replacing from donor" -ForegroundColor Yellow
                            dism /unmount-image /mountdir:$bootMnt /discard 2>&1 | Out-Null
                            if (Test-Path $donorBootWim) {
                                Copy-Item $donorBootWim $targetBootWim -Force
                                Write-Host "    [OK] boot.wim replaced from donor" -ForegroundColor Green
                                $recovered += "boot.wim (replaced)"
                            }
                        }
                        Remove-Item $bootMnt -Recurse -Force -EA SilentlyContinue | Out-Null
                    }
                    # --- 3. BCD recovery from donor ISO ---
                    # NOTE: bcdboot /s requires a real drive letter (volume), not a folder path.
                    # When working with an extracted ISO directory, the BCD must be recovered
                    # by copying it from the donor ISO (handled in step 1 above).
                    # bcdboot is only useful if the user is targeting an actual mounted volume.
                    $targetBcd = "$destDir\boot\bcd"
                    if (-not (Test-Path $targetBcd)) {
                        # Step 1 should have already restored it from the donor ISO.
                        # If it's still missing, the donor ISO did not contain a BCD.
                        Write-Host "`n  [!] BCD store still missing after donor recovery." -ForegroundColor Yellow
                        Write-Host "      Ensure the donor ISO is a retail/OEM Windows ISO with a boot\ directory." -ForegroundColor DarkGray
                    } else {
                        Write-Host "`n  [OK] BCD store present at $targetBcd" -ForegroundColor Green
                    }
                    # --- Report ---
                    Write-Host "`n  --- Boot Recovery Report ---" -ForegroundColor Cyan
                    if ($recovered.Count -gt 0) {
                        Write-Host "  Recovered $($recovered.Count) item(s):" -ForegroundColor Green
                        foreach ($r in $recovered) { Write-Host "    + $r" -ForegroundColor Green }
                        LW "Boot recovery: $($recovered -join ', ')"
                    }
                    if ($donorMissing.Count -gt 0) {
                        Write-Host "  Missing from donor ($($donorMissing.Count)):" -ForegroundColor Red
                        foreach ($m in $donorMissing) { Write-Host "    - $m" -ForegroundColor Red }
                    }
                    if ($recovered.Count -eq 0 -and $donorMissing.Count -eq 0) {
                        Write-Host "  [OK] All boot files present and healthy" -ForegroundColor Green
                    }
                    Cleanup-Donor -workFolder $dw
                }
            }
        }
    }
}
