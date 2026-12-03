# customize/05f-transform.ps1 — Visual Transformation Engine
# Applies a complete visual transformation pack in one operation.
# Pack folder structure:
#   wallpaper.jpg    -> img0 wallpaper
#   lockscreen.jpg   -> img100 lockscreen
#   theme.theme      -> Windows theme file
#   user.png         -> user account picture
#   sounds/          -> *.wav sound files
#   cursors/         -> cursor files
#   fonts/           -> *.ttf/*.otf font files
#   dlls/            -> imageres.dll, shell32.dll, etc.
#   tweaks.reg       -> registry tweaks for classic look
#   pack.json        -> (optional) manifest defining what to apply

$script:TransformPackDir = "$scriptDir\presets\transforms"

function Invoke-CustomizeTransform {
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Transformations require a WIM-based ISO." -ForegroundColor Yellow; return }

    Write-Host "`n  Visual Transformation Pack" -ForegroundColor Cyan
    Write-Host "  Apply a complete visual makeover in one step.`n" -ForegroundColor DarkGray

    $builtIns = @()
    if (Test-Path $script:TransformPackDir) {
        $builtIns = @(Get-ChildItem $script:TransformPackDir -Directory -EA SilentlyContinue | Sort-Object Name)
    }

    if ($builtIns.Count -gt 0) {
        Write-Host "  Built-in transformation templates:" -ForegroundColor Cyan
        for ($i=0; $i -lt $builtIns.Count; $i++) {
            $manifest = $null
            $mf = Join-Path $builtIns[$i].FullName "pack.json"
            if (Test-Path $mf) { try { $manifest = Get-Content $mf -Raw | ConvertFrom-Json } catch {} }
            $desc = if ($manifest -and $manifest.description) { $manifest.description } else { "Custom transformation pack" }
            $itemLabel = "$($i+1). $($builtIns[$i].Name)  -- $desc"
            Write-Host "    $itemLabel"
        }
        Write-Host "    $($builtIns.Count+1). Browse for custom transformation folder..."
        $choice = Read-Host "`n  Select"
        $idx = 0; [int]::TryParse($choice, [ref]$idx) | Out-Null
        if ($idx -ge 1 -and $idx -le $builtIns.Count) {
            $packDir = $builtIns[$idx-1].FullName
        } else {
            $packDir = Pick-Folder "Select transformation pack folder"
        }
    } else {
        $packDir = Pick-Folder "Select transformation pack folder"
    }

    if (-not $packDir -or -not (Test-Path $packDir)) { Write-Host "  No folder selected." -ForegroundColor Yellow; return }

    $manifest = $null; $mf = Join-Path $packDir "pack.json"
    if (Test-Path $mf) { try { $manifest = Get-Content $mf -Raw | ConvertFrom-Json } catch { Write-Host "  [!] Invalid pack.json, using auto-detection." -ForegroundColor Yellow } }

    $applied = @(); $skipped = @(); $failed = @()
    $packName = Split-Path $packDir -Leaf
    Write-Host "`n  Applying transformation from: $packName`n" -ForegroundColor Cyan

    # === 1. Wallpaper ===
    $wpExts = @('.jpg','.png','.bmp')
    $wp = $null
    $wpNames = @("wallpaper","img0","background","desktop")
    foreach ($ext in $wpExts) {
        foreach ($n in $wpNames) {
            $t = Join-Path $packDir "$n$ext"
            if (Test-Path $t) { $wp = $t; break }
        }
        if ($wp) { break }
    }
    if (-not $wp) {
        $foundImg = Get-ChildItem $packDir -File | Where-Object { $_.Extension -in $wpExts } | Select-Object -First 1
        if ($foundImg) { $wp = $foundImg.FullName }
    }
    if (-not $wp) {
        $b = Read-Host "  No wallpaper found in pack. Browse for one? [y/N]"
        if ($b -match '^[yY]') { $wp = Pick-File "Select wallpaper" "Images (*.jpg;*.png;*.bmp)|*.jpg;*.png;*.bmp" }
    }
    if ($wp) {
        $dst = "$mountDir\Windows\Web\Wallpaper\Windows"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $ext = [System.IO.Path]::GetExtension($wp)
        Copy-Item $wp "$dst\img0$ext" -Force
        $wpName = Split-Path $wp -Leaf
        if (Test-Path "$dst\img0$ext") { $applied += "Wallpaper ($wpName)" } else { $failed += "Wallpaper" }
    } else { $skipped += "Wallpaper (no image found)" }

    # === 2. Lockscreen ===
    $ls = $null; $lsNames = @("lockscreen","img100","lock")
    foreach ($ext in $wpExts) {
        foreach ($n in $lsNames) {
            $t = Join-Path $packDir "$n$ext"
            if (Test-Path $t) { $ls = $t; break }
        }
        if ($ls) { break }
    }
    if (-not $ls) {
        $b = Read-Host "  No lockscreen found in pack. Browse for one? [y/N]"
        if ($b -match '^[yY]') { $ls = Pick-File "Select lockscreen" "Images (*.jpg;*.png)|*.jpg;*.png" }
    }
    if ($ls) {
        $dst = "$mountDir\Windows\Web\Screen"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $ext = [System.IO.Path]::GetExtension($ls)
        Copy-Item $ls "$dst\img100$ext" -Force
        if (Test-Path "$dst\img100$ext") { $applied += "Lockscreen" } else { $failed += "Lockscreen" }
    } else { $skipped += "Lockscreen (no image found)" }

    # === 3. Theme file ===
    $theme = Get-ChildItem $packDir -File | Where-Object { $_.Extension -eq '.theme' } | Select-Object -First 1
    if (-not $theme) {
        $b = Read-Host "  No .theme file found in pack. Browse for one? [y/N]"
        if ($b -match '^[yY]') {
            $tFile = Pick-File "Select .theme file" "Theme files (*.theme)|*.theme"
            if ($tFile) { $theme = Get-Item $tFile }
        }
    }
    if ($theme) {
        $dst = "$mountDir\Windows\Resources\Themes"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        Copy-Item $theme.FullName "$dst\$($theme.Name)" -Force
        if (Test-Path "$dst\$($theme.Name)") { $applied += "Theme ($($theme.Name))" } else { $failed += "Theme" }
    } else { $skipped += "Theme (.theme file not found)" }

    # === 4. User picture ===
    $up = $null; $upNames = @("user","account","avatar")
    foreach ($ext in @('.png','.jpg')) {
        foreach ($n in $upNames) {
            $t = Join-Path $packDir "$n$ext"
            if (Test-Path $t) { $up = $t; break }
        }
        if ($up) { break }
    }
    if (-not $up) {
        $b = Read-Host "  No user picture found in pack. Browse for one? [y/N]"
        if ($b -match '^[yY]') { $up = Pick-File "Select user picture" "Images (*.png;*.jpg)|*.png;*.jpg" }
    }
    if ($up) {
        $dst = "$mountDir\ProgramData\Microsoft\User Account Pictures"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $c = 0
        $picNames = @("user.png","user-32.png","user-40.png","user-48.png","user-192.png","guest.png")
        foreach ($pn in $picNames) {
            Copy-Item $up "$dst\$pn" -Force
            if (Test-Path "$dst\$pn") { $c++ }
        }
        $applied += "User picture ($c variants)"
    } else { $skipped += "User picture (no image found)" }

    # === 5. Sounds ===
    $soundsDir = Get-ChildItem $packDir -Directory | Where-Object { $_.Name -match '(?i)^sounds?$' } | Select-Object -First 1
    $wavs = @()
    if ($soundsDir) { $wavs = @(Get-ChildItem $soundsDir.FullName -Filter *.wav -EA SilentlyContinue) }
    if ($wavs.Count -eq 0) {
        $b = Read-Host "  No sounds folder/.wav files found in pack. Browse for a sounds folder? [y/N]"
        if ($b -match '^[yY]') {
            $sf = Pick-Folder "Select sounds folder (.wav files)"
            if ($sf) { $wavs = @(Get-ChildItem -LiteralPath $sf -Filter *.wav -EA SilentlyContinue) }
        }
    }
    if ($wavs.Count -gt 0) {
        $dst = "$mountDir\Windows\Media"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $sc = 0
        foreach ($w in $wavs) {
            Copy-Item $w.FullName "$dst\$($w.Name)" -Force
            if (Test-Path "$dst\$($w.Name)") { $sc++ }
        }
        $applied += "Sounds ($sc files)"
    } else { $skipped += "Sounds (no .wav files)" }

    # === 6. Cursors ===
    $cursorsDir = Get-ChildItem $packDir -Directory | Where-Object { $_.Name -match '(?i)^cursors?$' } | Select-Object -First 1
    $curFiles = @()
    if ($cursorsDir) { $curFiles = @(Get-ChildItem $cursorsDir.FullName -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.cur','.ani' }) }
    if ($curFiles.Count -eq 0) {
        $b = Read-Host "  No cursors folder/.cur files found in pack. Browse for a cursors folder? [y/N]"
        if ($b -match '^[yY]') {
            $cf = Pick-Folder "Select cursors folder (.cur files)"
            if ($cf) { $curFiles = @(Get-ChildItem -LiteralPath $cf -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.cur','.ani' }) }
        }
    }
    if ($curFiles.Count -gt 0) {
        $dst = "$mountDir\Windows\Cursors"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $cc = 0
        foreach ($cr in $curFiles) {
            Copy-Item $cr.FullName "$dst\$($cr.Name)" -Force
            if (Test-Path "$dst\$($cr.Name)") { $cc++ }
        }
        $applied += "Cursors ($cc files)"
    } else { $skipped += "Cursors (no .cur/.ani files)" }

    # === 7. Fonts ===
    $fontsDir = Get-ChildItem $packDir -Directory | Where-Object { $_.Name -match '(?i)^fonts?$' } | Select-Object -First 1
    $fontFiles = @()
    if ($fontsDir) { $fontFiles = @(Get-ChildItem $fontsDir.FullName -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.ttf','.otf','.ttc' }) }
    if ($fontFiles.Count -eq 0) {
        $b = Read-Host "  No fonts folder/.ttf files found in pack. Browse for a fonts folder? [y/N]"
        if ($b -match '^[yY]') {
            $ff = Pick-Folder "Select fonts folder (.ttf/.otf files)"
            if ($ff) { $fontFiles = @(Get-ChildItem -LiteralPath $ff -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.ttf','.otf','.ttc' }) }
        }
    }
    if ($fontFiles.Count -gt 0) {
        $dst = "$mountDir\Windows\Fonts"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $fc = 0
        foreach ($fn in $fontFiles) {
            Copy-Item $fn.FullName "$dst\$($fn.Name)" -Force
            if (Test-Path "$dst\$($fn.Name)") { $fc++ }
        }
        $applied += "Fonts ($fc files)"
    } else { $skipped += "Fonts (no .ttf/.otf files)" }

    # === 8. DLL resource swap ===
    $dllsDir = Get-ChildItem $packDir -Directory | Where-Object { $_.Name -match '(?i)^dlls?$' } | Select-Object -First 1
    if (-not $dllsDir) {
        $b = Read-Host "  No dlls/ folder found in pack. Browse for a DLLs folder? [y/N]"
        if ($b -match '^[yY]') {
            $df = Pick-Folder "Select folder with modified DLLs"
            if ($df) { $dllsDir = Get-Item $df }
        }
    }
    if ($dllsDir -and $dllsDir.PSIsContainer) {
        $dllNames = @("imageres.dll","shell32.dll","explorerframe.dll","authui.dll","basebrd.dll","themeui.dll","uxtheme.dll")
        $dllPaths = @(
            "System32\imageres.dll",
            "System32\shell32.dll",
            "System32\explorerframe.dll",
            "System32\authui.dll",
            "Branding\Basebrd\basebrd.dll",
            "System32\themeui.dll",
            "System32\uxtheme.dll"
        )
        $dllDescs = @(
            "Icons, bitmaps, system visuals",
            "File Explorer icons, dialogs",
            "Navigation buttons, UI frames",
            "Login screen visuals",
            "OEM edition branding",
            "Visual style engine",
            "Theme UX"
        )
        $dc = 0
        for ($di = 0; $di -lt $dllNames.Count; $di++) {
            $src = Join-Path $dllsDir.FullName $dllNames[$di]
            if (Test-Path $src) {
                $dst = Join-Path $mountDir "Windows\$($dllPaths[$di])"
                $dstParent = Split-Path $dst -Parent
                if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
                Copy-Item $src $dst -Force -EA SilentlyContinue
                if (Test-Path $dst) { $dc++; Write-Host "    [DLL] $($dllNames[$di]) -> $($dllDescs[$di])" -ForegroundColor DarkGray }
            }
        }
        if ($dc -gt 0) { $applied += "DLLs ($dc patched)" } else { $skipped += "DLLs (no matching files found)" }
    } else { $skipped += "DLLs (no dlls/ folder)" }

    # === 9. Registry tweaks for classic look ===
    $tweaksReg = Get-ChildItem $packDir -File | Where-Object { $_.Name -match '(?i)^tweaks?\.reg$' } | Select-Object -First 1
    if (-not $tweaksReg) {
        $b = Read-Host "  No tweaks.reg found in pack. Browse for a .reg file? [y/N]"
        if ($b -match '^[yY]') {
            $rf = Pick-File "Select registry tweaks file" "Registry files (*.reg)|*.reg"
            if ($rf) { $tweaksReg = Get-Item $rf }
        }
    }
    if ($tweaksReg) {
        Write-Host "    [REG] Applying transformation tweaks..." -ForegroundColor DarkGray
        $hives = @(
            @{Hive="HKLM\zT_S"; File="$mountDir\Windows\System32\config\SOFTWARE"},
            @{Hive="HKLM\zT_Y"; File="$mountDir\Windows\System32\config\SYSTEM"},
            @{Hive="HKLM\zT_U"; File="$mountDir\Users\Default\ntuser.dat"}
        )
        $loaded = @()
        foreach ($h in $hives) {
            if (Test-Path $h.File) {
                reg query $h.Hive 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    reg load $h.Hive $h.File 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { $loaded += $h.Hive }
                } else { $loaded += $h.Hive }
            }
        }
        $content = Get-Content $tweaksReg.FullName -Raw
        # Remap registry paths to loaded offline hives.
        # HKEY_LOCAL_MACHINE\SOFTWARE -> zT_S (loaded SOFTWARE hive)
        # HKEY_LOCAL_MACHINE\SYSTEM   -> zT_Y (loaded SYSTEM hive)
        # HKEY_USERS\.DEFAULT         -> zT_U (loaded Default user ntuser.dat)
        # HKEY_CURRENT_USER           -> zT_U (Default user profile — the correct offline equivalent)
        $content = $content -replace 'HKEY_LOCAL_MACHINE\\SOFTWARE\\(.+)', 'HKEY_LOCAL_MACHINE\zT_S\$1'
        $content = $content -replace 'HKEY_LOCAL_MACHINE\\SYSTEM\\(.+)', 'HKEY_LOCAL_MACHINE\zT_Y\$1'
        $content = $content -replace 'HKEY_USERS\\.DEFAULT', 'HKEY_LOCAL_MACHINE\zT_U'
        $content = $content -replace 'HKEY_CURRENT_USER\\(.+)', 'HKEY_LOCAL_MACHINE\zT_U\$1'
        $tmp = "$env:TEMP\toolkit_transform.reg"
        $content | Out-File $tmp -Encoding Unicode
        reg import $tmp 2>&1 | Out-Null
        Remove-Item $tmp -Force -EA SilentlyContinue
        foreach ($h in $loaded) { reg unload $h 2>&1 | Out-Null }
        $applied += "Registry tweaks ($($tweaksReg.Name))"
    } else { $skipped += "Registry tweaks (no tweaks.reg file)" }

    # === Report ===
    Write-Host "`n  =======================================" -ForegroundColor Cyan
    Write-Host "    Transformation Complete" -ForegroundColor Cyan
    Write-Host "  =======================================" -ForegroundColor Cyan
    foreach ($a in $applied) { Write-Host "  [OK] $a" -ForegroundColor Green }
    foreach ($s in $skipped) { Write-Host "  [-] $s" -ForegroundColor DarkGray }
    foreach ($f in $failed)  { Write-Host "  [!] $f" -ForegroundColor Red }
    $color = if ($failed.Count -eq 0) { "Green" } else { "Yellow" }
    Write-Host "`n  $($applied.Count) applied, $($skipped.Count) skipped, $($failed.Count) failed" -ForegroundColor $color
    LW "Transformation pack applied: $packName - $($applied.Count) applied, $($skipped.Count) skipped, $($failed.Count) failed"
}
