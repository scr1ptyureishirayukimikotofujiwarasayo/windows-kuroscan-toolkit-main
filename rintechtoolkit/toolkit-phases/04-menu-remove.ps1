function Menu-Remove {
    while ($true) {
        if (-not $imageMounted) { Write-Host "Mount an image first (Source menu)." -ForegroundColor Yellow; return }
        if (-not $isWIM) { Write-Host "Cannot service non-WIM ISOs. Use nLite for XP/2003." -ForegroundColor Yellow; return }
        $c = Show-Menu "Remove" @("Interactive AppX package removal","Remove with preset list (.txt)","Component Packages (DISM /Remove-Package)","Built-in Removal Presets")
        switch ($c) {
            "1" {
                if ($winVer -in @("5.1","5.2","6.0","6.1")) { Write-Host "AppX packages require Windows 8+." -ForegroundColor Yellow; continue }
                if (-not $dismModuleAvailable) { Write-Host "DISM module not available. Install the Windows ADK." -ForegroundColor Yellow; continue }
                try { $pkgs = @(Get-AppxProvisionedPackage -Path $mountDir -EA Stop | Sort-Object PackageName) } catch { Write-Host "Failed to query AppX packages (DISM error)." -ForegroundColor Yellow; EL "Get-AppxProvisionedPackage failed: $_" "WARN"; continue }
                if ($pkgs.Count -eq 0) { Write-Host "No packages found." -ForegroundColor Yellow; continue }
                $result = Invoke-InteractiveSelector -title "Package Selection" -items $pkgs -itemLabelProperty "PackageName" -pageSize 15
                $rc = 0
                $result.Selected.GetEnumerator() | ? { $_.Value } | % {
                    $p = $result.Items[$_.Key]
                    Write-Host "  Removing: $($p.PackageName)" -ForegroundColor DarkGray
                    try {
                        dism /image:$mountDir /Remove-ProvisionedAppxPackage /PackageName:$p.PackageName 2>&1 | Out-Null
                        $rc++
                    } catch { EL "Remove failed: $($p.PackageName)" "WARN" }
                }
                Write-Host "[OK] Removed $rc packages" -ForegroundColor Green
            }
            "2" {
                if ($winVer -in @("5.1","5.2","6.0","6.1")) { Write-Host "AppX packages require Windows 8+." -ForegroundColor Yellow; continue }
                if (-not $dismModuleAvailable) { Write-Host "DISM module not available. Install the Windows ADK." -ForegroundColor Yellow; continue }
                $f = Pick-File "Select removal list (one package name per line)" "Text files (*.txt)|*.txt"
                if ($f) {
                    $list = Get-Content $f
                    $rc = 0; $total = ($list | ? { $_.Trim() -and $_ -notmatch '^#' }).Count; $cur = 0
                    foreach ($l in $list) {
                        $l = $l.Trim()
                        if ($l -and $l -notmatch '^#') {
                            $cur++
                            Write-Host "  [$cur/$total] Removing: $l" -ForegroundColor DarkGray
                            try {
                                dism /image:$mountDir /Remove-ProvisionedAppxPackage /PackageName:$l 2>&1 | Out-Null
                                $rc++
                            } catch { EL "Remove failed: $l" "WARN" }
                        }
                    }
                    Write-Host "[OK] Removed $rc packages" -ForegroundColor Green
                }
            }
            "3" {
                Write-Host "  Querying Windows component packages..." -ForegroundColor DarkGray
                $pkgs = Get-PackageList $mountDir
                if ($pkgs.Count -eq 0) { Write-Host "  No packages found." -ForegroundColor Yellow; continue }
                $result = Invoke-InteractiveSelector -title "Select Packages to Remove" -items @($pkgs) -itemLabelProperty "Name" -pageSize 14

                $selectedNames = @($result.Selected.GetEnumerator() | ? { $_.Value } | % { $result.Items[$_.Key].Name })
                if ($selectedNames.Count -eq 0) { Write-Host "  No packages selected." -ForegroundColor DarkGray; continue }

                $depGraph = Get-PackageDependencyTree $mountDir
                Show-DependencySummary -SelectedPackages $selectedNames -DepGraph $depGraph -mountDir $mountDir

                $hasCritical = $false; $hasHigh = $false
                foreach ($n in $selectedNames) { if ($depGraph[$n]) { if ($depGraph[$n].Risk -eq "Critical") { $hasCritical = $true }; if ($depGraph[$n].Risk -eq "High") { $hasHigh = $true } } }
                if ($hasCritical) {
                    Write-Host "[!] CRITICAL packages selected! Removing these WILL break Windows and prevent booting." -ForegroundColor Red
                    $confirm = Read-Host "  Type 'YES' to proceed anyway, or Enter to cancel"
                    if ($confirm -ne 'YES') { Write-Host "  Removal cancelled." -ForegroundColor DarkGray; continue }
                } elseif ($hasHigh) {
                    Write-Host "[!] HIGH-risk packages selected — removal may cause system instability." -ForegroundColor Yellow
                    $confirm = Read-Host "  Continue? [y/N]"
                    if ($confirm -notmatch '^[yY](es)?$') { Write-Host "  Removal cancelled." -ForegroundColor DarkGray; continue }
                } else {
                    $confirm = Read-Host "  Proceed with removal of $($selectedNames.Count) package(s)? [y/N]"
                    if ($confirm -notmatch '^[yY](es)?$') { Write-Host "  Removal cancelled." -ForegroundColor DarkGray; continue }
                }

                $rc = 0; $ec = 0
                foreach ($pkgName in $selectedNames) {
                    Write-Host "  Removing: $pkgName" -ForegroundColor DarkGray
                    dism /image:$mountDir /Remove-Package /PackageName:$pkgName 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { Write-Host "    [OK]" -ForegroundColor Green; $rc++ }
                    else { Write-Host "    [!] Failed" -ForegroundColor Red; EL "Remove-Package failed: $pkgName" "WARN"; $ec++ }
                }
                if ($rc -gt 0) { Write-Host "[OK] Removed $rc package(s)" -ForegroundColor Green }
                if ($ec -gt 0) { Write-Host "[!] $ec package(s) failed (check ErrorLogs)" -ForegroundColor Yellow }
            }
            "4" {
                $presetDir = "$scriptDir\presets"
                if (-not (Test-Path $presetDir)) { Write-Host "[!] Presets directory not found: $presetDir" -ForegroundColor Red; continue }
                $presetFiles = @(Get-ChildItem "$presetDir\*.txt" -EA SilentlyContinue | Sort-Object Name)
                if ($presetFiles.Count -eq 0) { Write-Host "[!] No preset files found." -ForegroundColor Red; continue }
                Write-Host "  Available presets:" -ForegroundColor Cyan
                for ($i=0; $i -lt $presetFiles.Count; $i++) {
                    $desc = switch -Wildcard ($presetFiles[$i].BaseName) {
                        "appx-bloat-free"  { "Safe AppX removal (weather, news, Xbox, etc.)" }
                        "appx-gaming"      { "Aggressive AppX removal + Store, Calculator, Photos" }
                        "packages-bloat-free" { "Safe component package removal (WMP, IE, WordPad)" }
                        "packages-gaming"  { "Heavy component removal (Holographic, Hello, Cortana)" }
                        default { "" }
                    }
                    Write-Host "    $($i+1). $($presetFiles[$i].BaseName)  $desc"
                }
                $pChoice = Read-Host "`n  Select preset number"
                $pIdx = 0; if (-not [int]::TryParse($pChoice, [ref]$pIdx) -or $pIdx -lt 1 -or $pIdx -gt $presetFiles.Count) { Write-Host "  Invalid selection." -ForegroundColor Yellow; continue }
                $presetFile = $presetFiles[$pIdx-1]
                $isAppx = $presetFile.BaseName -like "appx-*"
                Write-Host "  Loading preset: $($presetFile.BaseName)" -ForegroundColor DarkGray
                $lines = Get-Content $presetFile.FullName | Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' }
                if ($isAppx) {
                    if ($winVer -in @("5.1","5.2","6.0","6.1")) { Write-Host "[!] AppX presets require Windows 8+." -ForegroundColor Yellow; continue }
                    if (-not $dismModuleAvailable) { Write-Host "[!] DISM module not available for AppX removal. Install the Windows ADK." -ForegroundColor Yellow; continue }
                    $pkgs = try { @(Get-AppxProvisionedPackage -Path $mountDir -EA Stop) } catch { @() }
                    $rc = 0; $total = $lines.Count; $cur = 0
                    foreach ($line in $lines) {
                        $cur++
                        $match = $pkgs | Where-Object { $_.PackageName -like "*$line*" } | Select-Object -First 1
                        if ($match) {
                            Write-Host "  [$cur/$total] Removing: $line" -ForegroundColor DarkGray
                            try { dism /image:$mountDir /Remove-ProvisionedAppxPackage /PackageName:$match.PackageName 2>&1 | Out-Null; $rc++ } catch { EL "Preset AppX remove failed: $line" "WARN" }
                        } else { Write-Host "  [$cur/$total] Skipped (not found): $line" -ForegroundColor DarkGray }
                    }
                } else {
                    Write-Host "`n  Analyzing dependencies for $($lines.Count) preset package(s)..." -ForegroundColor DarkGray
                    $depGraph = Get-PackageDependencyTree $mountDir
                    Show-DependencySummary -SelectedPackages @($lines) -DepGraph $depGraph -mountDir $mountDir

                    $hasCritical = $false; $hasHigh = $false
                    foreach ($n in $lines) { if ($depGraph[$n]) { if ($depGraph[$n].Risk -eq "Critical") { $hasCritical = $true }; if ($depGraph[$n].Risk -eq "High") { $hasHigh = $true } } }
                    if ($hasCritical) {
                        Write-Host "[!] CRITICAL packages in this preset! Type 'YES' to proceed or Enter to cancel." -ForegroundColor Red
                        $confirm = Read-Host "  Confirm"
                        if ($confirm -ne 'YES') { Write-Host "  Cancelled." -ForegroundColor DarkGray; continue }
                    } elseif ($hasHigh) {
                        Write-Host "[!] HIGH-risk packages in this preset." -ForegroundColor Yellow
                        $confirm = Read-Host "  Continue? [y/N]"
                        if ($confirm -notmatch '^[yY](es)?$') { Write-Host "  Cancelled." -ForegroundColor DarkGray; continue }
                    } else {
                        $confirm = Read-Host "  Apply $($lines.Count) package(s) from preset? [y/N]"
                        if ($confirm -notmatch '^[yY](es)?$') { continue }
                    }
                    $rc = 0; $total = $lines.Count; $cur = 0
                    foreach ($line in $lines) {
                        $cur++
                        Write-Host "  [$cur/$total] Removing: $line" -ForegroundColor DarkGray
                        dism /image:$mountDir /Remove-Package /PackageName:$line 2>&1 | Out-Null
                        if ($LASTEXITCODE -eq 0) { $rc++ } else { EL "Package preset remove failed: $line (exit: $LASTEXITCODE)" "WARN" }
                    }
                }
                Write-Host "[OK] Removed $rc/$total items" -ForegroundColor Green
            }
            "B" { return }
        }
    }
}
