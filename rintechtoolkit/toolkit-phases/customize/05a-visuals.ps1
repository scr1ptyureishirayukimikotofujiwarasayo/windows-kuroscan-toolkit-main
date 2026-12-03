# customize/05a-visuals.ps1 — Visual customization tools (wallpaper, lockscreen, sounds, theme, OEM, look swap, file inject, custom merge)

function Get-VisualBasePath {
    if ($imageMounted) { return $mountDir }
    if ($sourceLoaded) { return $destDir }
    return $null
}

# Convert any image to JPG (Windows' default wallpaper/lockscreen must be .jpg)
function Convert-ImageToJpg {
    param([string]$src, [string]$destJpg)
    try {
        if (-not ('System.Drawing.Bitmap' -as [Type])) { Add-Type -AssemblyName System.Drawing -EA Stop }
        $destDir = Split-Path $destJpg -Parent
        if ($destDir -and -not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
        if (Test-Path -LiteralPath $destJpg) { Unlock-ImagePath $destJpg }   # existing img0/img100 is TrustedInstaller-owned + read-only
        $img = [System.Drawing.Image]::FromFile($src)
        try { $img.Save($destJpg, [System.Drawing.Imaging.ImageFormat]::Jpeg) } finally { $img.Dispose() }
        return (Test-Path $destJpg)
    } catch { EL "Image to JPG conversion failed for ${src}: $_" "WARN"; return $false }
}

# Point the default user profile at the wallpaper so new accounts actually get it
function Set-DefaultUserWallpaper {
    param([string]$mnt, [string]$imgPath = "C:\Windows\Web\Wallpaper\Windows\img0.jpg")
    $hive = "$mnt\Users\Default\ntuser.dat"
    if (-not (Test-Path $hive)) { return $false }
    reg query HKLM\zT_U 2>$null | Out-Null
    $loaded = ($LASTEXITCODE -eq 0)
    if (-not $loaded) { reg load HKLM\zT_U $hive 2>&1 | Out-Null; $loaded = ($LASTEXITCODE -eq 0) }
    if (-not $loaded) { EL "Set-DefaultUserWallpaper: hive load failed" "WARN"; return $false }
    reg add "HKLM\zT_U\Control Panel\Desktop" /v Wallpaper /t REG_SZ /d $imgPath /f 2>&1 | Out-Null
    reg add "HKLM\zT_U\Control Panel\Desktop" /v WallpaperStyle /t REG_SZ /d "10" /f 2>&1 | Out-Null
    reg add "HKLM\zT_U\Control Panel\Desktop" /v TileWallpaper /t REG_SZ /d "0" /f 2>&1 | Out-Null
    reg unload HKLM\zT_U 2>&1 | Out-Null
    return $true
}

# Disable Windows Spotlight (default ON) and force a fixed lock screen image
function Disable-LockScreenSpotlight {
    param([string]$mnt, [string]$imgPath = "C:\Windows\Web\Screen\img100.jpg")
    $any = $false
    $du = "$mnt\Users\Default\ntuser.dat"
    if (Test-Path $du) {
        reg query HKLM\zT_U 2>$null | Out-Null; $l = ($LASTEXITCODE -eq 0)
        if (-not $l) { reg load HKLM\zT_U $du 2>&1 | Out-Null; $l = ($LASTEXITCODE -eq 0) }
        if ($l) {
            $cdm = "HKLM\zT_U\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
            reg add $cdm /v RotatingLockScreenEnabled /t REG_DWORD /d 0 /f 2>&1 | Out-Null
            reg add $cdm /v RotatingLockScreenOverlayEnabled /t REG_DWORD /d 0 /f 2>&1 | Out-Null
            reg add $cdm /v "SubscribedContent-338387Enabled" /t REG_DWORD /d 0 /f 2>&1 | Out-Null
            reg unload HKLM\zT_U 2>&1 | Out-Null
            $any = $true
        }
    }
    $sw = "$mnt\Windows\System32\config\SOFTWARE"
    if (Test-Path $sw) {
        reg query HKLM\zT_S 2>$null | Out-Null; $l2 = ($LASTEXITCODE -eq 0)
        if (-not $l2) { reg load HKLM\zT_S $sw 2>&1 | Out-Null; $l2 = ($LASTEXITCODE -eq 0) }
        if ($l2) {
            reg add "HKLM\zT_S\Policies\Microsoft\Windows\Personalization" /v LockScreenImage /t REG_SZ /d $imgPath /f 2>&1 | Out-Null
            reg unload HKLM\zT_S 2>&1 | Out-Null
            $any = $true
        }
    }
    return $any
}

# Set a .theme as the default for new users and arm a first-logon apply (repaints reliably)
function Set-DefaultThemeActive {
    param([string]$mnt, [string]$themeOsPath)
    $du = "$mnt\Users\Default\ntuser.dat"
    if (-not (Test-Path $du)) { return $false }
    $stage = "$mnt\ProgramData\ThemePack"
    if (-not (Test-Path $stage)) { New-Item -ItemType Directory -Path $stage -Force | Out-Null }
    $applyLines = @(
        '@echo off',
        ('start "" "' + $themeOsPath + '"'),
        'timeout /t 6 /nobreak >nul',
        'taskkill /im SystemSettings.exe /f >nul 2>&1',
        'del "%~f0" >nul 2>&1'
    )
    [System.IO.File]::WriteAllText("$stage\ApplyDefaultTheme.cmd", ($applyLines -join "`r`n"), (New-Object System.Text.ASCIIEncoding))
    reg query HKLM\zT_U 2>$null | Out-Null; $l = ($LASTEXITCODE -eq 0)
    if (-not $l) { reg load HKLM\zT_U $du 2>&1 | Out-Null; $l = ($LASTEXITCODE -eq 0) }
    if (-not $l) { return $false }
    reg add "HKLM\zT_U\Software\Microsoft\Windows\CurrentVersion\Themes" /v CurrentTheme /t REG_SZ /d $themeOsPath /f 2>&1 | Out-Null
    reg add "HKLM\zT_U\Software\Microsoft\Windows\CurrentVersion\RunOnce" /v ApplyDefaultTheme /t REG_SZ /d "C:\ProgramData\ThemePack\ApplyDefaultTheme.cmd" /f 2>&1 | Out-Null
    reg unload HKLM\zT_U 2>&1 | Out-Null
    return $true
}

function Invoke-CustomizeVisuals {
    param([string]$c)
    $base = Get-VisualBasePath
    if (-not $base) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
    if (-not $imageMounted -and $c -in '6','7') { Write-Host "OEM and look swapper require a mounted WIM image." -ForegroundColor Yellow; return }
    switch ($c) {
        "1" {
            $f = Pick-File "Select wallpaper" "Images (*.jpg;*.png;*.bmp)|*.jpg;*.png;*.bmp"
            if ($f) {
                $wpDir = "$base\Windows\Web\Wallpaper\Windows"
                if (-not (Test-Path $wpDir)) { New-Item -ItemType Directory -Path $wpDir -Force | Out-Null }
                $dest = Join-Path $wpDir "img0.jpg"
                $ext = [System.IO.Path]::GetExtension($f).ToLower()
                $ok = $false
                if ($ext -eq ".jpg" -or $ext -eq ".jpeg") {
                    $ok = Copy-IntoImage $f $dest
                } else {
                    $ok = Convert-ImageToJpg $f $dest
                    if (-not $ok) {
                        $fallback = Join-Path $wpDir "img0$ext"
                        Copy-IntoImage $f $fallback | Out-Null
                        Write-Host "  [!] Could not convert to JPG; saved as img0$ext instead (may not apply automatically)." -ForegroundColor Yellow
                    }
                }
                if ($ok) {
                    Get-ChildItem $wpDir -Filter "img0.*" -EA SilentlyContinue | Where-Object { $_.Extension -ne ".jpg" } | ForEach-Object { Remove-Item $_.FullName -Force -EA SilentlyContinue }
                    Set-DefaultUserWallpaper $base | Out-Null
                    Write-Host "[OK] Wallpaper set as active default (img0.jpg)" -ForegroundColor Green
                    if (-not $imageMounted) { Write-Host "  [NOTE] Image is not mounted - this wrote to the extracted ISO, not the install image. Mount first for it to take effect." -ForegroundColor Yellow }
                } else {
                    Write-Host "[!] Wallpaper could not be set" -ForegroundColor Red
                }
            }
        }
        "2" {
            $f = Pick-File "Select lockscreen" "Images (*.jpg;*.png;*.bmp)|*.jpg;*.png;*.bmp"
            if ($f) {
                $lsDir = "$base\Windows\Web\Screen"
                if (-not (Test-Path $lsDir)) { New-Item -ItemType Directory -Path $lsDir -Force | Out-Null }
                $dest = Join-Path $lsDir "img100.jpg"
                $ext = [System.IO.Path]::GetExtension($f).ToLower()
                $ok = $false
                if ($ext -eq ".jpg" -or $ext -eq ".jpeg") {
                    $ok = Copy-IntoImage $f $dest
                } else {
                    $ok = Convert-ImageToJpg $f $dest
                    if (-not $ok) {
                        $fallback = Join-Path $lsDir "img100$ext"
                        Copy-IntoImage $f $fallback | Out-Null
                        Write-Host "  [!] Could not convert to JPG; saved as img100$ext instead." -ForegroundColor Yellow
                    }
                }
                if ($ok) {
                    Get-ChildItem $lsDir -Filter "img100.*" -EA SilentlyContinue | Where-Object { $_.Extension -ne ".jpg" } | ForEach-Object { Remove-Item $_.FullName -Force -EA SilentlyContinue }
                    Write-Host "[OK] Lockscreen set (img100.jpg)" -ForegroundColor Green
                    if ($imageMounted) {
                        $sp = Read-Host "  Windows Spotlight is ON by default and will hide this image. Disable Spotlight + force this lock screen? [Y/N]"
                        if ($sp -match '^[yY]') {
                            if (Disable-LockScreenSpotlight $base) { Write-Host "  [OK] Spotlight disabled; lock screen image forced for new users" -ForegroundColor Green }
                            else { Write-Host "  [!] Could not update Spotlight settings (registry hive load failed)" -ForegroundColor Yellow }
                        } else {
                            Write-Host "  [NOTE] Left Spotlight enabled - your lock screen image may not appear until Spotlight is turned off." -ForegroundColor Yellow
                        }
                    } else {
                        Write-Host "  [NOTE] Image is not mounted - mount the install image for the lock screen to take effect." -ForegroundColor Yellow
                    }
                } else {
                    Write-Host "[!] Lockscreen could not be set" -ForegroundColor Red
                }
            }
        }
        "3" { $f = Pick-File "Select user picture" "Images (*.png;*.jpg)|*.png;*.jpg"; if ($f) { $ud = "$base\ProgramData\Microsoft\User Account Pictures"; if (-not (Test-Path $ud)) { New-Item -ItemType Directory -Path $ud -Force | Out-Null }; $copied = 0; @("user.png","user-32.png","user-40.png","user-48.png","user-192.png","guest.png") | % { $dest = Join-Path $ud $_; if (Copy-IntoImage $f $dest) { $copied++ } }; if ($copied -gt 0) { Write-Host "[OK] User pic set ($copied files)" -ForegroundColor Green; Write-Host "  [NOTE] The same source image is used for all size variants (32px through 192px). Windows will scale it at runtime, but for best results use a square image at least 200x200px." -ForegroundColor Yellow } else { Write-Host "[!] User pic copy failed" -ForegroundColor Red } } }
        "4" { $f = Pick-Folder "Select sounds folder (.wav files)"; if ($f) { $sc = 0; $failed = @(); Get-ChildItem -LiteralPath $f -Filter *.wav -EA SilentlyContinue | % { $dest = Join-Path "$base\Windows\Media" $_.Name; if (Copy-IntoImage $_.FullName $dest) { $sc++ } else { EL "Sound copy failed: $($_.Name)" "WARN"; $failed += $_.Name } }; if ($failed.Count -gt 0) { Write-Host "  [!] $($failed.Count) file(s) failed: $($failed -join ', ')" -ForegroundColor Yellow } Write-Host "[OK] $sc sounds copied" -ForegroundColor Green } }
        "5" {
            $f = Pick-File "Select .theme file" "Theme files (*.theme)|*.theme"
            if ($f) {
                $td = "$base\Windows\Resources\Themes"
                if (-not (Test-Path $td)) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
                $themeLeaf = Split-Path $f -Leaf
                $dest = Join-Path $td $themeLeaf
                Copy-IntoImage $f $dest | Out-Null
                if (Test-Path $dest) {
                    Write-Host "[OK] Theme added to the image" -ForegroundColor Green
                    if ($imageMounted) {
                        $mk = Read-Host "  Set this theme as the active default for new users? [Y/N]"
                        if ($mk -match '^[yY]') {
                            $themeOsPath = "C:\Windows\Resources\Themes\$themeLeaf"
                            if (Set-DefaultThemeActive $base $themeOsPath) {
                                Write-Host "  [OK] Theme set as default; it will apply at first user logon" -ForegroundColor Green
                                Write-Host "  [NOTE] If this theme uses a custom .msstyles, it needs a uxtheme signature bypass" -ForegroundColor Yellow
                                Write-Host "         (e.g. SecureUxTheme) to load - see Customize option 17." -ForegroundColor Yellow
                            } else { Write-Host "  [!] Could not set theme active (hive load failed)" -ForegroundColor Yellow }
                        }
                    } else {
                        Write-Host "  [NOTE] Mount the install image to set this theme as the active default." -ForegroundColor Yellow
                    }
                } else { Write-Host "[!] Theme copy failed" -ForegroundColor Red }
            }
        }
        "6" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            $branded = $false
            $lf = Pick-File "Select OEM logo" "Images (*.png;*.bmp)|*.png;*.bmp"
            if ($lf) {
                $od = "$mountDir\Windows\System32\OOBE\info"
                if (-not (Test-Path $od)) { New-Item -ItemType Directory -Path $od -Force | Out-Null }
                $odDef = "$od\default"
                if (-not (Test-Path $odDef)) { New-Item -ItemType Directory -Path $odDef -Force | Out-Null }
                Copy-IntoImage $lf (Join-Path $od "logo.png") | Out-Null
                Copy-IntoImage $lf (Join-Path $od "logo.bmp") | Out-Null
                Copy-IntoImage $lf (Join-Path $odDef "logo.png") | Out-Null
                $branded = $true
            }
            $nm = Read-Host "OEM/Organization name (Enter=skip)"
            if ($nm) {
                $nm = $nm -replace '["&|<>%]', ''
                if ($nm) {
                    $hiveLoaded = $false
                    reg query HKLM\zT_S 2>$null | Out-Null
                    if ($LASTEXITCODE -ne 0) {
                        reg load HKLM\zT_S "$mountDir\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
                        $hiveLoaded = ($LASTEXITCODE -eq 0)
                    } else { $hiveLoaded = $true }
                    if ($hiveLoaded) {
                        reg add "HKLM\zT_S\Microsoft\Windows\CurrentVersion\OEMInformation" /v "Manufacturer" /t REG_SZ /d $nm /f 2>&1 | Out-Null
                        reg add "HKLM\zT_S\Microsoft\Windows NT\CurrentVersion" /v "RegisteredOwner" /t REG_SZ /d $nm /f 2>&1 | Out-Null
                        reg unload HKLM\zT_S 2>&1 | Out-Null
                        $branded = $true
                    } else { EL "OEM registry load failed" "WARN" }
                }
            }
            if ($branded) { Write-Host "[OK] OEM branding set" -ForegroundColor Green }
            else { Write-Host "  Nothing to set (no logo or name provided)." -ForegroundColor DarkGray }
        }
        "7" {
            if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
            Write-Host "  Look Swapper (donor ISO visuals)" -ForegroundColor Cyan
            Write-Host "  Copies wallpapers, themes, cursors, sounds, and user pictures" -ForegroundColor DarkGray
            Write-Host "  from a donor ISO into your mounted image." -ForegroundColor DarkGray
            Write-Host "  [!] Best results when donor and target are the SAME Windows version." -ForegroundColor Yellow
            Write-Host "  [!] For cross-version transformations (e.g. Vista -> Win10), use" -ForegroundColor Yellow
            Write-Host "  [!] Customize -> option 16 (Visual Transformation) instead.`n" -ForegroundColor Yellow
            $df = Pick-File "Select donor ISO (visuals source)" "ISO files (*.iso)|*.iso"
            if ($df) {
                $dw = "$script:workRoot\donor"
                if (Mount-DonorISO -isoPath $df -workFolder $dw) {
                    $dwim = Get-DonorWim $dw
                    if ($dwim) {
                        if (Mount-DonorWim -wimPath $dwim -mountDir "$dw\mount") {
                            $sw = 0; $totalFiles = 0
                            Write-Host "  Transferring wallpapers/themes/cursors..." -ForegroundColor DarkGray
                            $assetDirs = @("Web\Wallpaper","Resources\Themes","Cursors","Branding","Web\Screen")
                            foreach ($ad in $assetDirs) {
                                $sp = Join-Path "$dw\mount" "Windows\$ad"
                                $dp = Join-Path $mountDir "Windows\$ad"
                                if (Test-Path $sp) {
                                    if (-not (Test-Path $dp)) { New-Item -ItemType Directory -Path $dp -Force | Out-Null }
                                    $before = (Get-ChildItem $dp -Recurse -File -EA SilentlyContinue).Count
                                    & robocopy.exe $sp $dp /E /COPY:DT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
                                    $after = (Get-ChildItem $dp -Recurse -File -EA SilentlyContinue).Count
                                    $added = $after - $before
                                    if ($added -gt 0) {
                                        Write-Host "    [OK] ${ad}: $added file(s)" -ForegroundColor Green
                                        $sw++; $totalFiles += $added
                                    } else {
                                        Write-Host "    [-] ${ad}: no new files (already present or empty)" -ForegroundColor DarkGray
                                    }
                                } else {
                                    Write-Host "    [-] ${ad}: not found in donor" -ForegroundColor DarkGray
                                }
                            }
                            # --- Activate the donor look: copying asset folders is NOT enough.    ---
                            # --- Windows shows Web\Wallpaper\Windows\img0.jpg as the default       ---
                            # --- desktop background, so we must overwrite img0.jpg / img100.jpg and ---
                            # --- point the default user's registry at it, or nothing changes.      ---
                            Write-Host "  Applying donor default wallpaper & lockscreen (making the look active)..." -ForegroundColor DarkGray
                            $donorWin = "$dw\mount\Windows"
                            $donorWp = $null
                            $wpCandidates = @(
                                "$donorWin\Web\Wallpaper\Windows\img0.jpg",
                                "$donorWin\Web\Wallpaper\img0.jpg",
                                "$donorWin\Web\Wallpaper\img24.jpg",
                                "$donorWin\Web\Wallpaper\Web\Wallpaper\img0.jpg"
                            )
                            foreach ($cand in $wpCandidates) { if (Test-Path $cand) { $donorWp = $cand; break } }
                            if (-not $donorWp) {
                                $donorWp = Get-ChildItem "$donorWin\Web\Wallpaper" -Recurse -Include *.jpg,*.jpeg,*.png,*.bmp -EA SilentlyContinue |
                                    Sort-Object Length -Descending | Select-Object -First 1 | ForEach-Object { $_.FullName }
                            }
                            if ($donorWp -and (Test-Path $donorWp)) {
                                $tgtWpDir = "$mountDir\Windows\Web\Wallpaper\Windows"
                                if (-not (Test-Path $tgtWpDir)) { New-Item -ItemType Directory -Path $tgtWpDir -Force | Out-Null }
                                Copy-IntoImage $donorWp "$tgtWpDir\img0.jpg" | Out-Null
                                $tgtScreen = "$mountDir\Windows\Web\Screen"
                                if (-not (Test-Path $tgtScreen)) { New-Item -ItemType Directory -Path $tgtScreen -Force | Out-Null }
                                $donorLock = $null
                                @("$donorWin\Web\Screen\img100.jpg","$donorWin\Web\Screen\img105.jpg") | ForEach-Object { if (-not $donorLock -and (Test-Path $_)) { $donorLock = $_ } }
                                if (-not $donorLock) { $donorLock = $donorWp }
                                Copy-IntoImage $donorLock "$tgtScreen\img100.jpg" | Out-Null
                                # Point the default user's profile at the wallpaper so new users actually get it
                                $duHive = "$mountDir\Users\Default\ntuser.dat"
                                if (Test-Path $duHive) {
                                    reg query HKLM\zT_U 2>$null | Out-Null
                                    $duLoaded = ($LASTEXITCODE -eq 0)
                                    if (-not $duLoaded) { reg load HKLM\zT_U $duHive 2>&1 | Out-Null; $duLoaded = ($LASTEXITCODE -eq 0) }
                                    if ($duLoaded) {
                                        reg add "HKLM\zT_U\Control Panel\Desktop" /v Wallpaper /t REG_SZ /d "C:\Windows\Web\Wallpaper\Windows\img0.jpg" /f 2>&1 | Out-Null
                                        reg add "HKLM\zT_U\Control Panel\Desktop" /v WallpaperStyle /t REG_SZ /d "10" /f 2>&1 | Out-Null
                                        reg add "HKLM\zT_U\Control Panel\Desktop" /v TileWallpaper /t REG_SZ /d "0" /f 2>&1 | Out-Null
                                        reg unload HKLM\zT_U 2>&1 | Out-Null
                                    } else { EL "Look swap: failed to load default user hive for wallpaper" "WARN" }
                                }
                                Write-Host "    [OK] Set active wallpaper (img0.jpg) + lockscreen (img100.jpg) from donor" -ForegroundColor Green
                                Write-Host "         Source: $(Split-Path $donorWp -Leaf)" -ForegroundColor DarkGray
                                $sw++; $totalFiles += 2
                            } else {
                                Write-Host "    [-] No wallpaper image found in donor to set as the active background" -ForegroundColor Yellow
                            }
                            Write-Host "  Copying WAV sounds..." -ForegroundColor DarkGray
                            $wavDest = "$mountDir\Windows\Media"
                            if (-not (Test-Path $wavDest)) { New-Item -ItemType Directory -Path $wavDest -Force | Out-Null }
                            $wavCount = 0; $wavFailed = @()
                            $donorWavs = @(Get-ChildItem "$dw\mount\Windows\Media" -Filter *.wav -EA SilentlyContinue)
                            foreach ($wavFile in $donorWavs) {
                                if (Copy-IntoImage $wavFile.FullName (Join-Path $wavDest $wavFile.Name)) { $wavCount++ } else { EL "Wav skip: $($wavFile.Name)" "WARN"; $wavFailed += $wavFile.Name }
                            }
                            if ($wavCount -gt 0) { Write-Host "    [OK] $wavCount sound(s)" -ForegroundColor Green; $sw++; $totalFiles += $wavCount }
                            else { Write-Host "    [-] No .wav files found in donor Media" -ForegroundColor DarkGray }
                            if ($wavFailed.Count -gt 0) { Write-Host "    [!] $($wavFailed.Count) failed: $($wavFailed -join ', ')" -ForegroundColor Yellow }
                            Write-Host "  Transferring user account pictures..." -ForegroundColor DarkGray
                            $up = "$dw\mount\ProgramData\Microsoft\User Account Pictures"
                            if (Test-Path $up) {
                                $tp = "$mountDir\ProgramData\Microsoft\User Account Pictures"
                                if (-not (Test-Path $tp)) { New-Item -ItemType Directory -Path $tp -Force | Out-Null }
                                $before2 = (Get-ChildItem $tp -File -EA SilentlyContinue).Count
                                & robocopy.exe $up $tp /E /COPY:DT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
                                $after2 = (Get-ChildItem $tp -File -EA SilentlyContinue).Count
                                if ($after2 -gt $before2) { Write-Host "    [OK] User pics: $($after2 - $before2) file(s)" -ForegroundColor Green; $sw++; $totalFiles += ($after2 - $before2) }
                                else { Write-Host "    [-] User pics: already present" -ForegroundColor DarkGray }
                            } else {
                                Write-Host "    [-] No user account pictures in donor" -ForegroundColor DarkGray
                            }
                            if ($totalFiles -eq 0) {
                                Write-Host "`n  [!] No files were transferred. The donor ISO may be:" -ForegroundColor Yellow
                                Write-Host "      - The same ISO as your target" -ForegroundColor Yellow
                                Write-Host "      - A stripped/minimal ISO without visual assets" -ForegroundColor Yellow
                                Write-Host "      - A different Windows version with different paths" -ForegroundColor Yellow
                            }
                            # DLL resource patching
                            $ans = Read-Host "`n  Copy system DLL resources from donor? (icons/UI/login visuals) [y/N]"
                            if ($ans -match '^[yY](es)?$') {
                                Write-Host "  [CAUTION] DLL patching can cause boot failure if donor is different Windows version" -ForegroundColor Red
                                Write-Host "  Only proceed if donor and target are the same major version!" -ForegroundColor Red
                                $ans2 = Read-Host "  Are you sure? [y/N]"
                                if ($ans2 -match '^[yY](es)?$') {
                                    Write-Host "  Patching system DLLs..." -ForegroundColor DarkGray
                                    $dlls = @{
                                        "System32\imageres.dll" = "Icons, bitmaps, system visuals"
                                        "System32\shell32.dll" = "File Explorer icons, dialogs"
                                        "System32\explorerframe.dll" = "Navigation buttons, UI frames"
                                        "System32\authui.dll" = "Login screen visuals"
                                        "Branding\Basebrd\basebrd.dll" = "OEM logos, edition branding"
                                    }
                                    $dllCopied = 0
                                    $dlls.GetEnumerator() | % {
                                        $srcDll = Join-Path "$dw\mount" "Windows\$($_.Key)"
                                        $dstDll = Join-Path $mountDir "Windows\$($_.Key)"
                                        if (Test-Path $srcDll) {
                                            $dstFolder = Split-Path $dstDll -Parent
                                            if (-not (Test-Path $dstFolder)) { New-Item -ItemType Directory -Path $dstFolder -Force | Out-Null }
                                            Copy-IntoImage $srcDll $dstDll | Out-Null
                                            if (Test-Path $dstDll) {
                                                $dllCopied++
                                                Write-Host "    [OK] $($_.Key) - $($_.Value)" -ForegroundColor Green
                                            } else { Write-Host "    [-] $($_.Key) copy failed" -ForegroundColor DarkGray }
                                        } else { Write-Host "    [-] $($_.Key) not found in donor" -ForegroundColor DarkGray }
                                    }
                                    if ($dllCopied -gt 0) {
                                        Write-Host "  [OK] $dllCopied system DLL(s) patched" -ForegroundColor Green
                                        LW "DLL patched $dllCopied files from donor"
                                        $sw++
                                    }
                                }
                            }
                            Write-Host "[OK] Look swap: $sw asset types transferred" -ForegroundColor Green
                            Unmount-DonorWim -mountDir "$dw\mount"
                        } else { Write-Host "  [!] Donor WIM mount failed" -ForegroundColor Red }
                    } else { Write-Host "  [!] No install.wim or install.esd found in donor ISO" -ForegroundColor Red }
                    Cleanup-Donor -workFolder $dw
                }
            }
        }
        "8" {
            if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
            Write-Host "  Inject files/scripts into ISO..." -ForegroundColor Cyan
            Write-Host "  [TIP] To inject multiple files at once, use option 9 (Custom Files Merge) instead -- just place all files in a 'Custom' folder next to the toolkit script." -ForegroundColor DarkGray
            $src = Pick-File "Select file to inject" "All files (*.*)|*.*"
            if (-not $src) { Write-Host "  No file selected." -ForegroundColor Yellow }
            else {
                if (Test-Path $src) {
                    Write-Host "  Now browse to the destination folder inside the ISO..." -ForegroundColor Cyan
                    $dest = (Pick-Folder "Select destination folder inside the ISO" $base)
                    if ($dest) {
                        $destFile = Join-Path $dest (Split-Path $src -Leaf)
                        Copy-Item $src $dest -Force -EA SilentlyContinue
                        if (Test-Path $destFile) { Write-Host "  [OK] $(Split-Path $src -Leaf) injected" -ForegroundColor Green; LW "Injected $src to $dest" }
                        else { Write-Host "  [!] Copy failed" -ForegroundColor Red }
                    }
                } else { Write-Host "  [!] File not found" -ForegroundColor Red }
            }
        }
        "9" {
            if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
            $cf = Join-Path $toolkitRoot "Custom"
            if (Test-Path $cf) {
                Write-Host "Merging Custom folder..." -ForegroundColor DarkGray
                & robocopy.exe $cf $base /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
                if ($LASTEXITCODE -ge 8) { Write-Host "[!] Some files may not have copied" -ForegroundColor Yellow }
                Write-Host "[OK] Custom folder merged" -ForegroundColor Green
            } else { Write-Host "Create a 'Custom' folder next to the script with your files." -ForegroundColor Yellow }
        }
    }
}
