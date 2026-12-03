# tools/06c-donor-repair.ps1 -- Donor ISO repair (tool 9) and restore features from donor (tool 10)

function Invoke-ToolDonorRepair {
    param([string]$c)
    switch ($c) {
        "9" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            if ($winVer -in @("5.1","5.2","6.0","6.1")) { Write-Host "/RestoreHealth requires Windows 8+." -ForegroundColor Yellow; return }
            Write-Host "  Repair with Donor ISO" -ForegroundColor Cyan
            Write-Host "  This runs up to 6 automated repair passes. Each DISM pass may take" -ForegroundColor DarkGray
            Write-Host "  several minutes --- please be patient and do not close the window.`n" -ForegroundColor DarkGray
            $df = Pick-File "Select donor ISO to repair from" "ISO files (*.iso)|*.iso"
            if ($df) {
                $dw = "$script:workRoot\repair_donor"
                if (Mount-DonorISO -isoPath $df -workFolder $dw) {
                    $dwim = Get-DonorWim $dw
                    if ($dwim) {
                        if (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount") {
                            $rOK = $false

                            # Pass 1: CBS database reconciliation first (must precede RestoreHealth)
                            Write-Host "  [Pass 1/4] CBS reconciliation (/ResetBase)..." -ForegroundColor DarkGray
                            dism /image:$mountDir /Cleanup-Image /StartComponentCleanup /ResetBase 2>&1 | Out-Null
                            $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                            if ($rc -match 'healthy|No component') { $rOK = $true; Write-Host "  [REPAIRED] Pass 1 succeeded." -ForegroundColor Green; LW "Repaired via /ResetBase" }

                            # Pass 2: Donor ISO + /LimitAccess
                            if (-not $rOK) {
                                Write-Host "  [Pass 2/4] RestoreHealth from donor ISO..." -ForegroundColor DarkGray
                                dism /image:$mountDir /Cleanup-Image /RestoreHealth /Source:"$dw\mount\Windows" /LimitAccess 2>&1 | Out-Null
                                if ($LASTEXITCODE -ne 0) { EL "RestoreHealth pass2 failed exit: $LASTEXITCODE" "WARN" }
                                $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                if ($rc -match 'healthy|No component') { $rOK = $true; Write-Host "  [REPAIRED] Pass 2 succeeded." -ForegroundColor Green; LW "Repaired via donor ISO /LimitAccess" }
                            }

                            # Pass 3: Donor ISO + Windows Update
                            if (-not $rOK) {
                                Write-Host "  [Pass 3/4] RestoreHealth from donor ISO + Windows Update..." -ForegroundColor DarkGray
                                dism /image:$mountDir /Cleanup-Image /RestoreHealth /Source:"$dw\mount\Windows" 2>&1 | Out-Null
                                if ($LASTEXITCODE -ne 0) { EL "RestoreHealth pass3 failed exit: $LASTEXITCODE" "WARN" }
                                $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                if ($rc -match 'healthy|No component') { $rOK = $true; Write-Host "  [REPAIRED] Pass 3 succeeded." -ForegroundColor Green; LW "Repaired via donor + WU" }
                            }

                            # Pass 4: Windows Update only (last resort)
                            if (-not $rOK) {
                                Write-Host "  [Pass 4/4] RestoreHealth via Windows Update only..." -ForegroundColor DarkGray
                                dism /image:$mountDir /Cleanup-Image /RestoreHealth 2>&1 | Out-Null
                                if ($LASTEXITCODE -ne 0) { EL "RestoreHealth pass4 failed exit: $LASTEXITCODE" "WARN" }
                                $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                if ($rc -match 'healthy|No component') { $rOK = $true; Write-Host "  [REPAIRED] Pass 4 succeeded." -ForegroundColor Green; LW "Repaired via Windows Update" }
                            }

                            if (-not $rOK) {
                                Write-Host "  [!] DISM repair passes did not resolve all issues." -ForegroundColor Yellow
                                Write-Host "  Starting donor file recovery..." -ForegroundColor Cyan

                                # ==========================================================
                                # Pass 5: Donor file recovery - copy missing files directly
                                # ==========================================================
                                Write-Host "  [Pass 5/6] Donor file recovery (missing files only)..." -ForegroundColor DarkGray
                                $totalRecovered = 0
                                $recoveryTargets = @(
                                    @{Name="Sysprep";    Src="Windows\System32\Sysprep"; Dst="Windows\System32\Sysprep"},
                                    @{Name="System32";   Src="Windows\System32";         Dst="Windows\System32"},
                                    @{Name="SysWOW64";   Src="Windows\SysWOW64";         Dst="Windows\SysWOW64"}
                                )
                                foreach ($rt in $recoveryTargets) {
                                    $donorDir = "$dw\mount\$($rt.Src)"
                                    $targetDir = "$mountDir\$($rt.Dst)"
                                    if (-not (Test-Path $donorDir)) { continue }
                                    if (-not (Test-Path $targetDir)) {
                                        New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
                                    }
                                    $donorFiles = Get-ChildItem $donorDir -File -Recurse -ErrorAction SilentlyContinue
                                    $rtCount = 0
                                    foreach ($file in $donorFiles) {
                                        $relPath = $file.FullName.Substring($donorDir.Length).TrimStart('\')
                                        $dst = Join-Path $targetDir $relPath
                                        if (-not (Test-Path $dst)) {
                                            $dstParent = Split-Path $dst -Parent
                                            if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                                            try { Copy-Item $file.FullName $dst -Force -EA Stop; $rtCount++; $totalRecovered++ } catch { EL "Copy failed: $_" "WARN" }
                                        }
                                    }
                                    if ($rtCount -gt 0) {
                                        Write-Host "    [$($rt.Name)] Restored $rtCount missing file(s)" -ForegroundColor Green
                                        LW "Donor recovery: $rtCount files restored to $($rt.Dst)"
                                    }
                                }

                                # WinSxS targeted directory recovery (missing dirs only, no overwrites)
                                Write-Host "    [WinSxS] Scanning for missing component directories..." -ForegroundColor DarkGray
                                $donorSxS  = "$dw\mount\Windows\WinSxS"
                                $targetSxS = "$mountDir\Windows\WinSxS"
                                if ((Test-Path $donorSxS) -and (Test-Path $targetSxS)) {
                                    $donorDirs  = Get-ChildItem $donorSxS  -Directory -EA SilentlyContinue | Select-Object -ExpandProperty Name
                                    $targetSet  = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                                    Get-ChildItem $targetSxS -Directory -EA SilentlyContinue | ForEach-Object { $null = $targetSet.Add($_.Name) }
                                    $sxsCount = 0
                                    foreach ($d in $donorDirs) {
                                        if (-not $targetSet.Contains($d)) {
                                            try {
                                                $src = Join-Path $donorSxS  $d
                                                $dst = Join-Path $targetSxS $d
                                                Copy-Item $src $dst -Recurse -Force -EA Stop
                                                $sxsCount++; $totalRecovered++
                                            } catch { EL "WinSxS copy failed: $_" "WARN" }
                                        }
                                    }
                                    if ($sxsCount -gt 0) {
                                        Write-Host "    [WinSxS] Restored $sxsCount missing component dir(s)" -ForegroundColor Green
                                        LW "WinSxS recovery: $sxsCount dirs restored"
                                    } else {
                                        Write-Host "    [WinSxS] No missing component directories found" -ForegroundColor DarkGray
                                    }
                                }

                                Write-Host "  [Pass 5] Total restored: $totalRecovered item(s)" -ForegroundColor $(if($totalRecovered -gt 0){'Cyan'}else{'DarkGray'})

                                # Re-run CBS reconciliation after restoring files
                                if ($totalRecovered -gt 0) {
                                    Write-Host "    Re-running CBS reconciliation after file recovery..." -ForegroundColor DarkGray
                                    dism /image:$mountDir /Cleanup-Image /StartComponentCleanup /ResetBase 2>&1 | Out-Null
                                    $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                    if ($rc -match 'healthy|No component') {
                                        $rOK = $true
                                        Write-Host "  [REPAIRED] CBS reconciliation after file recovery succeeded." -ForegroundColor Green
                                        LW "Repaired after donor file recovery + /ResetBase"
                                    }
                                }

                            }

                            # ==========================================================
                            # Pass 6: Offline SFC - always runs after DISM passes
                            # ==========================================================
                            Write-Host "  [Pass 6/6] Offline SFC (DISM ScanHealth)..." -ForegroundColor DarkGray
                            $sfcOut = & dism /image:"$mountDir" /Cleanup-Image /ScanHealth /English 2>&1 | Out-String
                            LW "ScanHealth output: $($sfcOut -replace '\s+',' ')"
                            if ($sfcOut -match 'No component store corruption|component store is healthy') {
                                Write-Host "  [SFC OK] No file corruption detected." -ForegroundColor Green
                                if (-not $rOK) { $rOK = $true; LW "Image passes ScanHealth despite CheckHealth difference" }
                            } elseif ($sfcOut -match 'component store corruption') {
                                Write-Host "  [SFC] Corruption detected - attempting final RestoreHealth with donor..." -ForegroundColor Yellow
                                dism /image:$mountDir /Cleanup-Image /RestoreHealth /Source:"$dw\mount\Windows" 2>&1 | Out-Null
                                $rc = dism /image:$mountDir /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
                                if ($rc -match 'healthy|No component') {
                                    $rOK = $true
                                    Write-Host "  [REPAIRED] Post-SFC RestoreHealth succeeded." -ForegroundColor Green
                                    LW "Repaired via post-SFC RestoreHealth"
                                } else {
                                    Write-Host "  [SFC] Post-SFC repair did not fully succeed." -ForegroundColor Red
                                    EL "SFC + final RestoreHealth still failed" "WARN"
                                }
                            } else {
                                Write-Host "  [SFC] Scan result: $($sfcOut.Trim() -replace '\s{2,}',' ')" -ForegroundColor DarkGray
                            }

                            # Offline SFC (sfc /scannow) alongside DISM
                            Write-Host "  [Pass 6/6] Offline SFC (sfc /scannow)..." -ForegroundColor DarkGray
                            $offDrive  = (Split-Path $mountDir -Qualifier)
                            $sfcArgs   = @("/scannow", "/offbootdir=$offDrive\", "/offwindir=$mountDir\Windows")
                            $sfcResult = & sfc @sfcArgs 2>&1 | Out-String
                            LW "sfc /scannow output: $($sfcResult -replace '\s+',' ')"
                            if ($sfcResult -match 'did not find any integrity violations|no integrity violations') {
                                Write-Host "  [SFC OK] No integrity violations found." -ForegroundColor Green
                                if (-not $rOK) { $rOK = $true; LW "Image passes offline SFC" }
                            } elseif ($sfcResult -match 'found corrupt files and successfully repaired') {
                                Write-Host "  [SFC] Corrupt files found and repaired." -ForegroundColor Cyan
                                $rOK = $true; LW "SFC repaired corrupt files"
                            } elseif ($sfcResult -match 'found corrupt files but was unable to fix') {
                                Write-Host "  [SFC] Corrupt files found but SFC could not repair all of them." -ForegroundColor Yellow
                                EL "SFC unable to fix all corrupt files" "WARN"
                            } else {
                                Write-Host "  [SFC] $($sfcResult.Trim() -replace '\s{2,}',' ')" -ForegroundColor DarkGray
                            }

                            # Final report
                            if ($rOK) {
                                Write-Host "  [OK] Image repair completed successfully." -ForegroundColor Green
                                LW "Repair completed"
                            } else {
                                Write-Host "  [!] Image could not be fully repaired after 6 passes." -ForegroundColor Red
                                Write-Host "      Ultra Micro Mode corruption requires restoring deleted files." -ForegroundColor Yellow
                                Write-Host "      The ISO may still install; Windows Update/SFC will not work online." -ForegroundColor Yellow
                                EL "All 6 repair passes failed" "WARN"
                            }
                            Unmount-DonorWim -mountDir "$dw\mount"
                        } else { Write-Host "  [!] Failed to mount donor WIM" -ForegroundColor Red }
                    } else { Write-Host "  [!] No install.wim found in donor ISO" -ForegroundColor Red }
                    Cleanup-Donor -workFolder $dw
                }
            }
        }
        "10" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            if (-not $isWIM) { Write-Host "Cannot service non-WIM ISOs." -ForegroundColor Yellow; return }
            $df = Pick-File "Select donor ISO (feature source)" "ISO files (*.iso)|*.iso"
            if ($df) {
                $dw = "$script:workRoot\feat_donor"
                if (Mount-DonorISO -isoPath $df -workFolder $dw) {
                    $dwim = Get-DonorWim $dw
                    if ($dwim) {
                        if (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount") {
                            Write-Host "  Reading available features from donor..." -ForegroundColor DarkGray
                            $feats = Get-EnabledFeatures "$dw\mount"
                            $flist = $feats.Keys | Sort-Object
                            if ($flist.Count -eq 0) { Write-Host "  [!] No enabled features found in donor" -ForegroundColor Yellow }
                            else {
                                $descs = @{
                                    "NetFx3" = ".NET Framework 3.5 (required by older apps)"
                                    "NetFx4-AdvSrvs" = ".NET Framework 4.8 Advanced Services"
                                    "Printing-PrintToPDFServices-Features" = "Print to PDF"
                                    "Printing-XPSServices-Features" = "XPS document writer/viewer"
                                    "Printing-Foundation-Features" = "Printing and document services"
                                    "MediaPlayback" = "Windows Media Player"
                                    "WindowsMediaPlayer" = "Windows Media Player (legacy)"
                                    "SearchEngine-Client-Package" = "Windows Search"
                                    "MSRDC-Infrastructure" = "Remote Desktop Connection"
                                    "SMB1Protocol" = "SMB 1.0/CIFS sharing (legacy)"
                                    "SMB1Protocol-Client" = "SMB 1.0/CIFS client"
                                    "SMB1Protocol-Server" = "SMB 1.0/CIFS server"
                                    "SimpleTCP" = "Simple TCP/IP services"
                                    "TelnetClient" = "Telnet client"
                                    "TFTP" = "TFTP client"
                                    "TIFFIFilter" = "TIFF iFilter (OCR indexing)"
                                    "LegacyComponents" = "DirectPlay (legacy gaming)"
                                    "WorkFolders-Client" = "Work Folders client"
                                    "IIS-WebServerRole" = "IIS Web Server (full role)"
                                    "IIS-WebServer" = "IIS Web Server core engine"
                                    "IIS-ASPNET45" = "IIS ASP.NET 4.8 support"
                                    "HypervisorPlatform" = "Hypervisor Platform (WSL2 VMware VirtualBox)"
                                    "VirtualMachinePlatform" = "Virtual Machine Platform (WSL2)"
                                    "Microsoft-Windows-Subsystem-Linux" = "Windows Subsystem for Linux (WSL)"
                                    "Containers" = "Windows Containers"
                                    "Containers-DisposableClientVM" = "Windows Sandbox"
                                    "Client-ProjFS" = "Projected File System (needed by WSL2)"
                                    "Client-DeviceLockdown" = "Device Lockdown / Assigned Access / Kiosk mode"
                                    "Client-UnifiedWriteFilter" = "Unified Write Filter (disk write protection)"
                                    "Internet-Explorer-Optional-amd64" = "Internet Explorer 11"
                                    "FaxServicesClientPackage" = "Windows Fax and Scan"
                                    "MicrosoftWindowsPowerShellV2Root" = "PowerShell 2.0 Engine (backward compat)"
                                    "NetFx4" = ".NET Framework 4.x Runtime"
                                    "SNMP" = "SNMP protocol (network monitoring)"
                                    "WCF-Services45" = "WCF Services (.NET 4.8)"
                                    "WCF-HTTP-Activation45" = "WCF HTTP Activation"
                                    "WCF-TCP-Activation45" = "WCF TCP Activation"
                                    "SmbDirect" = "SMB Direct / RDMA networking"
                                    "HyperV" = "Hyper-V"
                                    "HyperV-PowerShell" = "Hyper-V PowerShell cmdlets"
                                    "Microsoft-Hyper-V-Management-Clients" = "Hyper-V Manager GUI"
                                    "OpenSSH-Server" = "OpenSSH Server"
                                    "OpenSSH-Client" = "OpenSSH Client"
                                }
                                $result = Invoke-InteractiveSelector -title "Feature Selection" -items $flist -itemLabelProperty "" -descriptions $descs -pageSize 12
                                $rc = 0; $ec = 0
                                $srcPath = "$dw\mount\Windows\WinSxS"
                                $result.Selected.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object {
                                    $fn = $result.Items[$_.Key]
                                    Write-Host "  Restoring: $fn" -ForegroundColor DarkGray
                                    try {
                                        dism /image:$mountDir /Enable-Feature /FeatureName:$fn /All /Source:$srcPath /LimitAccess 2>&1 | Out-Null
                                        if ($LASTEXITCODE -eq 0) {
                                            Write-Host "    [OK] $fn restored" -ForegroundColor Green
                                            $rc++
                                        } else {
                                            Write-Host "    [!] $fn failed (may already be present)" -ForegroundColor Red
                                            EL "Feature restore failed: $fn (exit: $LASTEXITCODE)" "WARN"; $ec++
                                        }
                                    } catch {
                                        Write-Host "    [!] $fn error" -ForegroundColor Red
                                        EL "Feature restore error: $fn" "WARN"; $ec++
                                    }
                                }
                                Write-Host "[OK] Restored $rc features" -ForegroundColor Green
                                if ($ec -gt 0) { Write-Host "[!] $ec features failed (check ErrorLogs)" -ForegroundColor Yellow }
                                LW "Restored $rc features from donor ISO - $ec failed"
                            }
                            Unmount-DonorWim -mountDir "$dw\mount"
                        } else { Write-Host "  [!] Failed to mount donor WIM" -ForegroundColor Red }
                    } else { Write-Host "  [!] No install.wim found in donor ISO" -ForegroundColor Red }
                    Cleanup-Donor -workFolder $dw
                }
            }
        }
        "14" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            Write-Host "  Restore DLLs from Donor ISO (missing only)" -ForegroundColor Cyan
            Write-Host "  Copies DLLs present in the donor but absent in the target image.`n" -ForegroundColor DarkGray

            # Scope selection
            $inclSysWOW = (Read-Host "  Include SysWOW64? [Y/N]").Trim().ToUpper() -eq 'Y'
            $inclSxS    = (Read-Host "  Include WinSxS?   [Y/N]").Trim().ToUpper() -eq 'Y'

            $df = Pick-File "Select donor ISO" "ISO files (*.iso)|*.iso"
            if (-not $df) { return }

            $dw = "$script:workRoot\dll_donor"
            if (-not (Mount-DonorISO -isoPath $df -workFolder $dw)) { return }
            $dwim = Get-DonorWim $dw
            if (-not $dwim) { Write-Host "  [!] No install.wim found in donor ISO" -ForegroundColor Red; Cleanup-Donor -workFolder $dw; return }
            if (-not (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount")) { Write-Host "  [!] Failed to mount donor WIM" -ForegroundColor Red; Cleanup-Donor -workFolder $dw; return }

            $scanTargets = [System.Collections.Generic.List[hashtable]]::new()
            $scanTargets.Add(@{ Name = "System32";  Src = "Windows\System32";  Dst = "Windows\System32"  })
            if ($inclSysWOW) { $scanTargets.Add(@{ Name = "SysWOW64"; Src = "Windows\SysWOW64"; Dst = "Windows\SysWOW64" }) }
            if ($inclSxS)    { $scanTargets.Add(@{ Name = "WinSxS";   Src = "Windows\WinSxS";   Dst = "Windows\WinSxS"   }) }

            $grandTotal = 0
            foreach ($st in $scanTargets) {
                $donorDir  = "$dw\mount\$($st.Src)"
                $targetDir = "$mountDir\$($st.Dst)"
                if (-not (Test-Path $donorDir)) {
                    Write-Host "  [$($st.Name)] Donor directory not found, skipping." -ForegroundColor DarkGray
                    continue
                }

                Write-Host "  [$($st.Name)] Scanning for missing DLLs..." -ForegroundColor DarkGray
                $donorDlls = Get-ChildItem $donorDir -Filter "*.dll" -Recurse -File -ErrorAction SilentlyContinue
                $stCount   = 0
                foreach ($dll in $donorDlls) {
                    $relPath = $dll.FullName.Substring($donorDir.Length).TrimStart('\')
                    $dst     = Join-Path $targetDir $relPath
                    if (-not (Test-Path $dst)) {
                        $dstParent = Split-Path $dst -Parent
                        if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                        try {
                            Copy-Item $dll.FullName $dst -Force -ErrorAction Stop
                            $stCount++; $grandTotal++
                        } catch {
                            EL "DLL copy failed [$($st.Name)]: $relPath - $_" "WARN"
                        }
                    }
                }
                if ($stCount -gt 0) {
                    Write-Host "  [$($st.Name)] Restored $stCount missing DLL(s)" -ForegroundColor Green
                    LW "DLL restore [$($st.Name)]: $stCount DLLs copied"
                } else {
                    Write-Host "  [$($st.Name)] No missing DLLs found" -ForegroundColor DarkGray
                }
            }

            if ($grandTotal -gt 0) {
                Write-Host "`n  [OK] Total DLLs restored: $grandTotal" -ForegroundColor Green
                LW "DLL restore complete: $grandTotal total DLLs restored from donor"
            } else {
                Write-Host "`n  [OK] No missing DLLs found across selected locations." -ForegroundColor DarkGray
                LW "DLL restore: nothing to restore"
            }

            Unmount-DonorWim -mountDir "$dw\mount"
            Cleanup-Donor -workFolder $dw
        }
    }
}
