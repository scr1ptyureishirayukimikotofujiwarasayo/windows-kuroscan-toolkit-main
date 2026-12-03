
function Save-Image {
    param([switch]$NoConfirm)
    if (-not $isWIM) { Write-Host "Nothing to save (non-WIM ISO)." -ForegroundColor Yellow; return }
    if (-not $imageMounted) { Write-Host "No image mounted." -ForegroundColor Yellow; return }
    if (-not $NoConfirm) {
        $yn = Read-Host "  This will commit all changes and unmount the image. Continue? [Y/N]"
        if ($yn -notmatch '^[yY](es)?$') { Write-Host "  Save cancelled." -ForegroundColor DarkGray; return }
    }
    # Ensure registry hives are unloaded before commit
    $hiveProblems = @()
    @("HKLM\zT_S","HKLM\zT_Y","HKLM\zT_U","HKLM\zWR_S","HKLM\zWR_Y") | % {
        reg query $_ 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            reg unload $_ 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                EL "Failed to unload $_ before commit (exit: $LASTEXITCODE)" "WARN"
                $hiveProblems += $_
            }
        }
    }
    if ($hiveProblems.Count -gt 0) {
        Write-Host "[!] Could not unload registry hive(s): $($hiveProblems -join ', ')" -ForegroundColor Yellow
        Write-Host "    DISM cannot commit the WIM while these hives are still loaded." -ForegroundColor Yellow
        Write-Host "    Close any processes that may have locked them, then try saving again." -ForegroundColor Yellow
    }
    [System.GC]::Collect()
    [System.GC]::WaitForPendingFinalizers()
    Write-Host "Unmounting and saving (this may take a few minutes)..." -ForegroundColor DarkGray
    $dismCommitOut = & dism /unmount-image "/mountdir:$mountDir" /commit 2>&1
    $dismCommitExit = $LASTEXITCODE
    if ($dismCommitExit -ne 0) {
        Write-Host "[!] WIM commit FAILED (DISM exit: $dismCommitExit)" -ForegroundColor Red
        Write-Host "    Your modifications have NOT been saved to the WIM." -ForegroundColor Red
        Write-Host "--- DISM output ---" -ForegroundColor DarkGray
        $dismCommitOut | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
        Write-Host "-------------------" -ForegroundColor DarkGray
        EL "Unmount/commit failed exit: $dismCommitExit`n$($dismCommitOut -join "`n")" "ERROR"
        return
    }
    $script:imageMounted = $false
    Write-Host "[OK] Image saved - WIM committed successfully" -ForegroundColor Green
}

function Build-ISO {
    if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
    if ($imageMounted) {
        Write-Host "  [!] Image is still mounted -- saving changes before building..." -ForegroundColor Yellow
        Save-Image -NoConfirm
        if ($imageMounted) { Write-Host "[!] Save failed -- build aborted. Resolve the issue and save manually." -ForegroundColor Red; return }
    }
    if (-not $outputISO) { $n = Read-Host "Output ISO name (no extension)"; if ([string]::IsNullOrWhiteSpace($n)) { $n = "WinCustom" } }
    else { $n = [System.IO.Path]::GetFileNameWithoutExtension($outputISO) }
    $n = ($n -replace '[<>:"/\\|?*\x00-\x1F]', '').Trim()
    if ([string]::IsNullOrWhiteSpace($n)) { $n = "WinCustom" }
    $outDir = if ($outputISO) { $d = Split-Path $outputISO -Parent; if ($d) { $d } else { $toolkitRoot } } else { $toolkitRoot }
    $script:outputFile = Join-Path $outDir "$n.iso"
    # oscdimg
    $oe = $null
    $oscSearchPaths = @()
    $pfList = @($env:ProgramW6432, ${env:ProgramFiles}, ${env:ProgramFiles(x86)}, "C:\Program Files", "C:\Program Files (x86)") | Where-Object { $_ } | Select-Object -Unique
    foreach ($r in $pfList) {
        $oscSearchPaths += "$r\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
        $oscSearchPaths += "$r\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\x86\Oscdimg\oscdimg.exe"
        $oscSearchPaths += "$r\Windows Kits\8.1\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
    }
    $oscSearchPaths += "$scriptDir\oscdimg.exe"
    $oscSearchPaths += "$toolkitRoot\oscdimg.exe"
    $oscSearchPaths += "$env:SystemDrive\Windows\System32\oscdimg.exe"
    $oscSearchPaths += "$env:LOCALAPPDATA\Microsoft\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
    foreach ($a in $oscSearchPaths) { if (Test-Path $a) { $oe = $a; break } }
    if (-not $oe) {
        Write-Host "Downloading oscdimg.exe..." -ForegroundColor DarkGray
        $kitsDir = Join-Path $toolkitRoot "Oscdimg"
        New-Item -ItemType Directory -Path $kitsDir -Force | Out-Null
        $oe = Join-Path $kitsDir 'oscdimg.exe'
        $adkTmp = Join-Path $kitsDir "adk_temp"
        New-Item -ItemType Directory -Path $adkTmp -Force | Out-Null
        $downloaded = $false
        try {
            $adkLinks = @(
                "https://go.microsoft.com/fwlink/?linkid=2290227",
                "https://go.microsoft.com/fwlink/?linkid=2271337",
                "https://go.microsoft.com/fwlink/?linkid=2243391"
            )
            # Verified cab (75,416 bytes) that holds oscdimg.exe, under the ADK download dir
            $cabName = "5d984200acbde182fd99cbfbe9bad133.cab"
            $loc = $null
            foreach ($adkUrl in $adkLinks) {
                if ($downloaded) { break }
                try {
                    # Resolve fwlink via HttpWebRequest: Invoke-WebRequest -MaximumRedirection 0
                    # leaves $_.Exception.Response as $null on PS 5.1. Follow chained fwlinks too.
                    $curUrl = $adkUrl
                    $loc = $null
                    for ($hop = 0; $hop -lt 3; $hop++) {
                        $req = [System.Net.HttpWebRequest]::Create($curUrl)
                        $req.AllowAutoRedirect = $false
                        $req.Method = "GET"
                        $req.Timeout = 15000
                        $resp = $req.GetResponse()
                        try { $next = $resp.Headers["Location"] } finally { $resp.Close() }
                        if (-not $next) { $loc = $null; break }
                        if ($next -match '^https://go\.microsoft\.com/fwlink') { $curUrl = $next; continue }
                        $loc = $next
                        break
                    }
                    if (-not $loc) { continue }
                    # Keep only the directory part (a link may resolve straight to a setup .exe)
                    $baseUrl = $loc
                    if ($baseUrl -notmatch '/$') { $baseUrl = $baseUrl.Substring(0, $baseUrl.LastIndexOf('/') + 1) }
                    $cabUrl = $baseUrl + "Installers/" + $cabName
                    Invoke-WebRequest $cabUrl -OutFile "$adkTmp\o.cab" -UseBasicParsing -EA Stop -TimeoutSec 120
                    if (Test-Path "$adkTmp\o.cab") {
                        expand.exe -F:* "$adkTmp\o.cab" $adkTmp 2>&1 | Out-Null
                        $extracted = Get-ChildItem $adkTmp -File -Filter "fil*" | Select-Object -First 1
                        if ($extracted) { Move-Item $extracted.FullName $oe -Force | Out-Null; $downloaded = $true }
                        else {
                            Get-ChildItem $adkTmp -Recurse -Filter "oscdimg.exe" | Select-Object -First 1 | ForEach-Object { Copy-Item $_.FullName $oe -Force; $downloaded = $true }
                        }
                    }
                } catch {}
            }
        } catch { EL "oscdimg download error: $_" "ERROR" }
        Remove-Item $adkTmp -Recurse -Force -EA SilentlyContinue | Out-Null
    }
    if (-not (Test-Path $oe)) {
        Write-Host "[!] oscdimg.exe not found and could not be downloaded automatically." -ForegroundColor Red
        Write-Host "    Install the Windows ADK Deployment Tools from:" -ForegroundColor Yellow
        Write-Host "    https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install" -ForegroundColor Yellow
        Write-Host "    Then copy oscdimg.exe next to isoToolkit.ps1 or to System32." -ForegroundColor Yellow
        return
    }
    # Boot files vary by version (oscdimg -bootdata takes ONE arg: -bootdata:N#platform,emulation,bootfile#...)
    $efs = Join-Path $destDir "boot\etfsboot.com"
    $efy = Join-Path $destDir "efi\Microsoft\boot\efisys.bin"
    $bootData = ""
    if ($winVer -eq "5.1" -or $winVer -eq "5.2") {
        $efs = Join-Path $destDir "i386\bootfix.bin"
        if (-not (Test-Path $efs)) { $efs = Join-Path $destDir "boot\etfsboot.com" }
        if (Test-Path $efs) { $bootData = "-bootdata:1#p0,e,b$efs" }
        else { Write-Host "[!] No XP boot sector found, building without boot" -ForegroundColor Yellow }
    } elseif ((Test-Path $efs) -and (Test-Path $efy)) {
        $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
    } elseif (Test-Path $efs) {
        $bootData = "-bootdata:1#p0,e,b$efs"
    }
    $oscOpts = @('-m','-o','-h','-u2','-udfver102', "-l$n", $destDir, $outputFile)
    if ($bootData) { $oscOpts = @($bootData) + $oscOpts }

    # Remove stale output file so file-existence check reliably reflects THIS build
    if (Test-Path $outputFile) {
        Write-Host "  Removing previous output file to ensure a clean build..." -ForegroundColor DarkGray
        Remove-Item $outputFile -Force -EA SilentlyContinue | Out-Null
    }
    # Create output directory if it does not exist
    $outParent = Split-Path $outputFile -Parent
    if ($outParent -and -not (Test-Path $outParent)) {
        New-Item -ItemType Directory -Path $outParent -Force | Out-Null
    }

    Write-Host "  Building ISO (this may take several minutes)..." -ForegroundColor DarkGray
    $frames = @('|','/','-','\'); $fi = 0
    $oscLog = Join-Path $env:TEMP "isotoolkit_osc_$([System.IO.Path]::GetRandomFileName()).log"
    # Wrap each argument in a single-element array to prevent Start-Job from flattening nested arrays
    $buildJob = Start-Job -ArgumentList (,$oe),(,$oscOpts),(,$oscLog) -ScriptBlock {
        param($exeArr,$oArgsArr,$log)
        $exe = $exeArr[0]; $oArgs = $oArgsArr; $log = $log[0]
        $out = & $exe @oArgs 2>&1
        $out | Out-File $log -Encoding UTF8 -EA SilentlyContinue
        return $LASTEXITCODE
    }
    while ($buildJob.State -eq 'Running') {
        Write-Host "`r  $($frames[$fi % 4]) Building ISO..." -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 200; $fi++
    }
    Write-Host "`r                                   " -NoNewline
    $oscExit = Receive-Job $buildJob -EA SilentlyContinue
    Remove-Job $buildJob -Force -EA SilentlyContinue
    if ($null -eq $oscExit) { $oscExit = -1 }

    if (Test-Path $outputFile) {
        $size = [math]::Round((Get-Item $outputFile).Length/1MB,1)
        if ($oscExit -ne 0) {
            Write-Host "[!] oscdimg exited with code $oscExit - ISO may be incomplete or non-bootable." -ForegroundColor Yellow
            Write-Host "    Output: $outputFile ($size MB)" -ForegroundColor Yellow
            LW "oscdimg exit $oscExit; output may be incomplete: $outputFile"
            if (Test-Path $oscLog) {
                Write-Host "--- oscdimg output ---" -ForegroundColor DarkGray
                Get-Content $oscLog | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
                Write-Host "----------------------" -ForegroundColor DarkGray
            }
        } else {
            Write-Host "[OK] $outputFile ($size MB)" -ForegroundColor Green
            LW "ISO built successfully: $outputFile ($size MB)"
        }
    } else {
        Write-Host "[!] ISO creation FAILED (oscdimg exit: $oscExit)" -ForegroundColor Red
        EL "oscdimg failed exit: $oscExit" "ERROR"
        if (Test-Path $oscLog) {
            Write-Host "--- oscdimg output ---" -ForegroundColor DarkGray
            Get-Content $oscLog | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
            Write-Host "----------------------" -ForegroundColor DarkGray
        }
    }
    Remove-Item $oscLog -Force -EA SilentlyContinue | Out-Null
}

# =========================================== MENUS ===========================================
function Show-Menu { param([string]$t,[string[]]$o)
    Write-Host "`n  --- $t ---" -ForegroundColor Cyan
    for ($i=0; $i -lt $o.Count; $i++) { Write-Host "  $($i+1). $($o[$i])" }
    Write-Host "  B. Back" -ForegroundColor DarkGray
    $raw = Read-Host "`n  Choice"
    return $raw.Trim().ToUpper()
}
