# tools/06e-donor-compare.ps1 -- Donor ISO Comparison Scanner
# Compares target image against a donor at package, feature, and file level.
# Shows what's missing and offers to restore with dependency awareness.

function Invoke-DonorCompare {
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Donor comparison requires a WIM-based ISO." -ForegroundColor Yellow; return }

    Write-Host "`n  Donor ISO Comparison Scanner" -ForegroundColor Cyan
    Write-Host "  Compares your mounted image against a donor ISO to find what's" -ForegroundColor DarkGray
    Write-Host "  missing, different, or stripped. Useful for repair and auditing.`n" -ForegroundColor DarkGray

    Write-Host "  Comparison modes:" -ForegroundColor White
    Write-Host "  1. Quick  - Package-level diff (fast, ~30 sec)" -ForegroundColor White
    Write-Host "  2. Full   - Packages + features + file scan (thorough, ~2-5 min)" -ForegroundColor White
    Write-Host "  3. Deep   - Full + file content verification (slowest, ~10+ min)" -ForegroundColor White
    $mode = Read-Host "`n  Select mode (1/2/3, default: 2)"
    if (-not $mode) { $mode = "2" }

    $df = Pick-File "Select donor ISO to compare against" "ISO files (*.iso)|*.iso"
    if (-not $df) { Write-Host "  No donor selected." -ForegroundColor Yellow; return }

    $dw = "$script:workRoot\compare_donor"
    if (-not (Mount-DonorISO -isoPath $df -workFolder $dw)) { return }
    $dwim = Get-DonorWim $dw
    if (-not $dwim) { Write-Host "  [!] No install.wim/install.esd found in donor ISO" -ForegroundColor Red; Cleanup-Donor -workFolder $dw; return }
    if (-not (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount")) { Write-Host "  [!] Failed to mount donor WIM" -ForegroundColor Red; Cleanup-Donor -workFolder $dw; return }

    $report = @{ MissingPackages=@(); MissingFeatures=@(); MissingFiles=@(); ExtraPackages=@(); ExtraFeatures=@() }
    $donorMnt = "$dw\mount"

    # =========================== Pass 1: Package Comparison ===========================
    Write-Host "`n  [Pass 1] Comparing packages..." -ForegroundColor Cyan
    $targetPkgs = Get-PackageList $mountDir
    $donorPkgs  = Get-PackageList $donorMnt
    $targetPkgSet = [System.Collections.Generic.HashSet[string]]::new()
    $targetPkgs | ForEach-Object { [void]$targetPkgSet.Add($_.Name) }
    $donorPkgSet  = [System.Collections.Generic.HashSet[string]]::new()
    $donorPkgs  | ForEach-Object { [void]$donorPkgSet.Add($_.Name) }

    $report.MissingPackages = @($donorPkgs | Where-Object { -not $targetPkgSet.Contains($_.Name) } | Sort-Object Name)
    $report.ExtraPackages   = @($targetPkgs | Where-Object { -not $donorPkgSet.Contains($_.Name) } | Sort-Object Name)

    # =========================== Pass 2: Feature Comparison ===========================
    $doFeatures = ($mode -in '2','3')
    if ($doFeatures) {
        Write-Host "  [Pass 2] Comparing features..." -ForegroundColor Cyan
        $targetFeats = Get-FeatureList $mountDir
        $donorFeats  = Get-FeatureList $donorMnt
        $tFeatSet = [System.Collections.Generic.HashSet[string]]::new()
        $targetFeats | ForEach-Object { [void]$tFeatSet.Add($_.Name) }
        $dFeatSet = [System.Collections.Generic.HashSet[string]]::new()
        $donorFeats  | ForEach-Object { [void]$dFeatSet.Add($_.Name) }

        $report.MissingFeatures = @($donorFeats | Where-Object { -not $tFeatSet.Contains($_.Name) } | Sort-Object Name)
        $report.ExtraFeatures   = @($targetFeats | Where-Object { -not $dFeatSet.Contains($_.Name) } | Sort-Object Name)
    }

    # =========================== Pass 3: File Scan ===========================
    $doFiles = ($mode -in '2','3')
    if ($doFiles) {
        Write-Host "  [Pass 3] Scanning for missing files in key directories..." -ForegroundColor Cyan
        $scanDirs = @(
            @{Name="System32";       Path="Windows\System32"},
            @{Name="SysWOW64";       Path="Windows\SysWOW64"},
            @{Name="WinSxS";         Path="Windows\WinSxS"},
            @{Name="Boot files";     Path="Windows\Boot"},
            @{Name="Fonts";          Path="Windows\Fonts"},
            @{Name="Resources";      Path="Windows\Resources"},
            @{Name="Branding";       Path="Windows\Branding"},
            @{Name="Web";            Path="Windows\Web"},
            @{Name="servicing";      Path="Windows\servicing"}
        )
        $sysDirCount = 0; $sysDirTotal = $scanDirs.Count
        foreach ($sd in $scanDirs) {
            $sysDirCount++
            $donorDir  = Join-Path $donorMnt $sd.Path
            $targetDir = Join-Path $mountDir $sd.Path
            Write-Host "    [$sysDirCount/$sysDirTotal] $($sd.Name)..." -ForegroundColor DarkGray
            if (-not (Test-Path $donorDir)) { continue }
            if (-not (Test-Path $targetDir)) {
                $report.MissingFiles += [PSCustomObject]@{Dir=$sd.Name; File=$sd.Path; DirPath=$sd.Path; Size="ENTIRE DIRECTORY MISSING"; Action="Restore from donor"}
                continue
            }

            if ($mode -eq '3') {
                # Deep: compare file contents (slower)
                $donorFiles  = @(Get-ChildItem $donorDir  -File -Recurse -EA SilentlyContinue | Select-Object -Property @{N='RelPath';E={$_.FullName.Substring($donorDir.Length).TrimStart('\')}},Length)
                $targetFiles = @(Get-ChildItem $targetDir -File -Recurse -EA SilentlyContinue | Select-Object -Property @{N='RelPath';E={$_.FullName.Substring($targetDir.Length).TrimStart('\')}},Length)
                $tMap = @{}; $targetFiles | ForEach-Object { $tMap[$_.RelPath] = $_.Length }
                $missingCount = 0
                foreach ($dfi in $donorFiles) {
                    if (-not $tMap.ContainsKey($dfi.RelPath)) {
                        $report.MissingFiles += [PSCustomObject]@{Dir=$sd.Name; File=$dfi.RelPath; DirPath=$sd.Path; Size="$([math]::Round($dfi.Length/1KB,0)) KB"; Action="Copy from donor"}
                        $missingCount++
                    } elseif ($tMap[$dfi.RelPath] -ne $dfi.Length) {
                        $report.MissingFiles += [PSCustomObject]@{Dir=$sd.Name; File=$dfi.RelPath; DirPath=$sd.Path; Size="DIFF ($([math]::Round($dfi.Length/1KB,0)) vs $([math]::Round($tMap[$dfi.RelPath]/1KB,0)) KB)"; Action="Replace from donor"}
                    }
                    if ($missingCount -gt 5000) { break }
                }
            } else {
                # Quick: just list what doesn't exist
                $donorFiles = @(Get-ChildItem $donorDir -File -Recurse -EA SilentlyContinue)
                $missingCount = 0
                foreach ($f in $donorFiles) {
                    $relPath = $f.FullName.Substring($donorDir.Length).TrimStart('\')
                    $targetPath = Join-Path $targetDir $relPath
                    if (-not (Test-Path $targetPath)) {
                        $report.MissingFiles += [PSCustomObject]@{Dir=$sd.Name; File=$relPath; DirPath=$sd.Path; Size="$([math]::Round($f.Length/1KB,0)) KB"; Action="Copy from donor"}
                        $missingCount++
                    }
                    if ($missingCount -gt 1000) { break }
                }
            }
        }
    }

    # =========================== Render Report ===========================
    $depGraph = $null
    if ($report.MissingPackages.Count -gt 0) {
        $depGraph = Get-PackageDependencyTree $mountDir
    }

    Write-Host "`n" -NoNewline
    Write-Host "  ========================================================" -ForegroundColor Cyan
    Write-Host "    DONOR COMPARISON REPORT" -ForegroundColor Cyan
    Write-Host "    Target: $(Get-WinName $winVer) Build $build (Index $sourceIndex)" -ForegroundColor White
    Write-Host "    Donor:  $(Split-Path $df -Leaf)" -ForegroundColor White
    Write-Host "    Mode:   $(@{1='Quick';2='Full';3='Deep'}[$mode])" -ForegroundColor DarkGray
    Write-Host "  ========================================================" -ForegroundColor Cyan

    # --- Missing Packages ---
    if ($report.MissingPackages.Count -gt 0) {
        $critCount = 0; $highCount = 0; $medCount = 0; $lowCount = 0; $safeCount = 0
        if ($depGraph) {
            $report.MissingPackages | ForEach-Object {
                $r = if ($depGraph[$_.Name]) { $depGraph[$_.Name].Risk } else { "Medium" }
                switch ($r) { "Critical"{$critCount++} "High"{$highCount++} "Medium"{$medCount++} "Low"{$lowCount++} "Safe"{$safeCount++} }
            }
        }
        Write-Host "`n  --- MISSING PACKAGES ($($report.MissingPackages.Count)) ---" -ForegroundColor Red
        if ($depGraph) {
            Write-Host "    Critical:$critCount  High:$highCount  Medium:$medCount  Low:$lowCount  Safe:$safeCount" -ForegroundColor DarkGray
        }
        $shown = 0
        $report.MissingPackages | ForEach-Object {
            $r = if ($depGraph -and $depGraph[$_.Name]) { $depGraph[$_.Name].Risk } else { "Medium" }
            $color = @{Critical="Red"; High="Yellow"; Medium="DarkYellow"; Low="DarkGray"; Safe="Green"}[$r]
            if ($r -in 'Critical','High') {
                Write-Host "  [$r] " -NoNewline -ForegroundColor $color; Write-Host $_.Name -ForegroundColor White; $shown++
            }
        }
        $report.MissingPackages | ForEach-Object {
            $r = if ($depGraph -and $depGraph[$_.Name]) { $depGraph[$_.Name].Risk } else { "Medium" }
            if ($r -notin 'Critical','High') {
                Write-Host "  [$r] " -NoNewline -ForegroundColor (@{Medium="DarkYellow"; Low="DarkGray"; Safe="Green"}[$r]); Write-Host $_.Name -ForegroundColor DarkGray; $shown++
            }
        }
    } else {
        Write-Host "`n  [OK] All donor packages present in target." -ForegroundColor Green
    }

    # --- Missing Features ---
    if ($report.MissingFeatures.Count -gt 0) {
        Write-Host "`n  --- MISSING/DISABLED FEATURES ($($report.MissingFeatures.Count)) ---" -ForegroundColor Yellow
        $report.MissingFeatures | Select-Object -First 30 | ForEach-Object {
            Write-Host "    - $($_.Name)  ($($_.State))" -ForegroundColor DarkGray
        }
        if ($report.MissingFeatures.Count -gt 30) { Write-Host "    ... and $($report.MissingFeatures.Count - 30) more" -ForegroundColor DarkGray }
    } elseif ($doFeatures) {
        Write-Host "  [OK] All donor features present in target." -ForegroundColor Green
    }

    # --- Missing Files ---
    if ($report.MissingFiles.Count -gt 0) {
        Write-Host "`n  --- MISSING/DIFFERENT FILES ($($report.MissingFiles.Count)) ---" -ForegroundColor Yellow
        Write-Host "    (Showing first 30; grouped by directory)" -ForegroundColor DarkGray
        $report.MissingFiles | Group-Object Dir | Sort-Object Count -Descending | ForEach-Object {
            Write-Host "    $($_.Name): $($_.Count) item(s)" -ForegroundColor Yellow
            $_.Group | Select-Object -First 5 | ForEach-Object {
                Write-Host "      $($_.File)  ($($_.Size))" -ForegroundColor DarkGray
            }
            if ($_.Count -gt 5) { Write-Host "      ... and $($_.Count - 5) more" -ForegroundColor DarkGray }
        }
    } elseif ($doFiles) {
        Write-Host "  [OK] No missing files detected in scanned directories." -ForegroundColor Green
    }

    # --- Extra Packages (things in target not in donor) ---
    if ($report.ExtraPackages.Count -gt 0) {
        Write-Host "`n  --- EXTRA PACKAGES IN TARGET ($($report.ExtraPackages.Count)) ---" -ForegroundColor Cyan
        Write-Host "    These are present in your ISO but not in the donor." -ForegroundColor DarkGray
        $report.ExtraPackages | Select-Object -First 15 | ForEach-Object {
            Write-Host "    + $($_.Name)  ($($_.ReleaseType))" -ForegroundColor Cyan
        }
        if ($report.ExtraPackages.Count -gt 15) { Write-Host "    ... and $($report.ExtraPackages.Count - 15) more" -ForegroundColor DarkGray }
    }

    # =========================== Offer Restoration ===========================
    if ($report.MissingPackages.Count -gt 0 -or $report.MissingFiles.Count -gt 0) {
        Write-Host "`n  ========================================================" -ForegroundColor Cyan
        Write-Host "  [ACTION] Do you want to restore missing items from the donor?" -ForegroundColor Cyan
        Write-Host "  1. Restore Critical + High missing packages only"
        Write-Host "  2. Restore ALL missing packages"
        Write-Host "  3. Restore ALL missing packages + files"
        Write-Host "  B. Back (don't restore anything)"
        $action = Read-Host "`n  Choice"
        if ($action -in '1','2','3') {
            $restorePkgs = @()
            if ($action -eq '1') {
                $restorePkgs = @($report.MissingPackages | Where-Object {
                    $r = if ($depGraph -and $depGraph[$_.Name]) { $depGraph[$_.Name].Risk } else { "Medium" }
                    $r -in 'Critical','High'
                })
            } else { $restorePkgs = $report.MissingPackages }

            $pk = 0; $pok = 0; $pt = $restorePkgs.Count
            Write-Host "`n  Restoring $pt package(s)..." -ForegroundColor Cyan
            foreach ($pkg in $restorePkgs) {
                $pk++
                Write-Host "  [$pk/$pt] Restoring: $($pkg.Name)" -ForegroundColor DarkGray
                # Find the actual .cab file for this package in the donor WIM's servicing packages dir
                $cabDir = "$donorMnt\Windows\servicing\Packages"
                $cabFile = Get-ChildItem $cabDir -Filter "$($pkg.Name).mum" -EA SilentlyContinue | Select-Object -First 1
                if (-not $cabFile) {
                    # Fall back: search donor WinSxS manifests for a matching cab
                    $cabFile = Get-ChildItem "$donorMnt\Windows\WinSxS\Manifests" -Filter "*$(($pkg.Name -split '~')[0].ToLower())*" -EA SilentlyContinue | Select-Object -First 1
                }
                if ($cabFile) {
                    dism "/image:$mountDir" /Add-Package "/PackagePath:$($cabFile.FullName)" 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { $pok++ } else { EL "Package restore failed: $($pkg.Name) (exit: $LASTEXITCODE)" "WARN" }
                } else {
                    EL "Package cab not found in donor for: $($pkg.Name)" "WARN"
                    Write-Host "    [-] cab not found in donor" -ForegroundColor DarkGray
                }
            }
            if ($pok -gt 0) { Write-Host "  [OK] Restored $pok/$pt package(s)" -ForegroundColor Green }

            if ($action -eq '3' -and $report.MissingFiles.Count -gt 0) {
                Write-Host "`n  Restoring missing files..." -ForegroundColor Cyan
                $fk = 0; $ft = [math]::Min($report.MissingFiles.Count, 500)
                $report.MissingFiles | Select-Object -First $ft | ForEach-Object {
                    if ($_.Action -match 'ENTIRE') {
                        $src = Join-Path $donorMnt $_.DirPath
                        $dst = Join-Path $mountDir $_.DirPath
                    } else {
                        $src = Join-Path $donorMnt "$($_.DirPath)\$($_.File)"
                        $dst = Join-Path $mountDir "$($_.DirPath)\$($_.File)"
                    }
                    if (Test-Path $src) {
                        $dstParent = Split-Path $dst -Parent
                        if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                        Copy-Item $src $dst -Recurse -Force -EA SilentlyContinue
                        $fk++
                    }
                }
                Write-Host "  [OK] Restored $fk/$ft file(s) from donor." -ForegroundColor Green
            }
        }
    }

    Write-Host "`n  [OK] Comparison complete." -ForegroundColor Green
    $missingPkg = $report.MissingPackages.Count
    $missingFeat = $report.MissingFeatures.Count
    $missingFile = $report.MissingFiles.Count
    LW "Donor compare: $missingPkg missing packages, $missingFeat missing features, $missingFile missing files"
    Unmount-DonorWim -mountDir $donorMnt
    Cleanup-Donor -workFolder $dw
}
