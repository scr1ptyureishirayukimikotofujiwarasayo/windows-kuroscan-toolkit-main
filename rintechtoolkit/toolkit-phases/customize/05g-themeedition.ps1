# customize/05g-themeedition.ps1 - Themed Edition Builder (first-boot theming pipeline)
#
# Produces "make Windows version A look like version B" style ISOs the way the
# modding community actually does it, instead of the boot-breaking whole-DLL swap:
#   - loose assets (wallpaper/lockscreen/cursors/sounds/fonts/user pic) are applied
#     OFFLINE into the mounted image right now (version-agnostic, always safe)
#   - a target-compatible .theme/.msstyles + theming enablers (SecureUxTheme,
#     OpenShell, ExplorerPatcher, ...) are staged and applied at FIRST BOOT
#
# Theme pack folder layout (see presets\themepacks\_TEMPLATE):
#   themepack.json   - manifest (optional; folders are auto-detected if absent)
#   wallpaper.jpg    - desktop background (set active as img0.jpg)
#   lockscreen.jpg   - lock screen (set active as img100.jpg)
#   user.png         - account picture
#   themes\          - .theme + .msstyles (+ resource subfolders) for the TARGET OS
#   sounds\          - *.wav
#   cursors\         - *.cur / *.ani
#   fonts\           - *.ttf / *.otf
#   tools\           - silent installers run at first boot (SecureUxTheme, OpenShell)

function Get-ThemePackManifest {
    param([string]$packDir)
    $mf = Join-Path $packDir "themepack.json"
    if (Test-Path $mf) {
        try { return Get-Content $mf -Raw | ConvertFrom-Json }
        catch { Write-Host "  [!] Invalid themepack.json - falling back to folder auto-detection." -ForegroundColor Yellow }
    }
    return $null
}

function Invoke-ThemedEdition {
    if (-not $imageMounted) { Write-Host "Mount an image first." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Themed Edition requires a WIM-based ISO." -ForegroundColor Yellow; return }

    Write-Host "`n  Themed Edition Builder (first-boot theming)" -ForegroundColor Cyan
    Write-Host "  Builds a 'looks like another Windows' ISO the reliable way:" -ForegroundColor DarkGray
    Write-Host "   - loose assets (wallpaper/lockscreen/cursors/sounds/fonts) applied offline now" -ForegroundColor DarkGray
    Write-Host "   - theming tools + .theme applied at FIRST BOOT (no DLL swap, will not break boot)`n" -ForegroundColor DarkGray

    # ---- choose pack ----
    $packDir = ""
    $packRoot = "$scriptDir\presets\themepacks"
    $packs = @()
    if (Test-Path $packRoot) {
        $packs = @(Get-ChildItem $packRoot -Directory -EA SilentlyContinue | Sort-Object Name)
    }
    if ($packs.Count -gt 0) {
        Write-Host "  Available theme packs:" -ForegroundColor Cyan
        for ($i=0; $i -lt $packs.Count; $i++) {
            $m = Get-ThemePackManifest $packs[$i].FullName
            $d = if ($m -and $m.description) { $m.description } else { "theme pack" }
            Write-Host "    $($i+1). $($packs[$i].Name)  -- $d"
        }
        Write-Host "    $($packs.Count+1). Browse for a theme pack folder..."
        $choice = Read-Host "`n  Select"
        $idx = 0; [int]::TryParse($choice, [ref]$idx) | Out-Null
        if ($idx -ge 1 -and $idx -le $packs.Count) { $packDir = $packs[$idx-1].FullName }
        else { $packDir = Pick-Folder "Select theme pack folder" }
    } else {
        $packDir = Pick-Folder "Select theme pack folder"
    }
    if (-not $packDir -or -not (Test-Path $packDir)) { Write-Host "  No pack selected." -ForegroundColor Yellow; return }

    $manifest = Get-ThemePackManifest $packDir
    $packName = if ($manifest -and $manifest.name) { $manifest.name } else { Split-Path $packDir -Leaf }
    Write-Host "`n  Building themed edition: $packName`n" -ForegroundColor Cyan

    $applied = @(); $skipped = @()

    # ===== 1. Offline loose assets =====
    # Wallpaper (set as active default img0.jpg)
    $wp = $null
    foreach ($n in @("wallpaper.jpg","wallpaper.png","wallpaper.bmp","img0.jpg")) { $t = Join-Path $packDir $n; if (Test-Path $t) { $wp = $t; break } }
    if ($wp) {
        $dst = "$mountDir\Windows\Web\Wallpaper\Windows"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        Copy-IntoImage $wp "$dst\img0.jpg" | Out-Null
        if (Test-Path "$dst\img0.jpg") { $applied += "Wallpaper (img0.jpg)" } else { $skipped += "Wallpaper" }
    } else { $skipped += "Wallpaper (none in pack)" }

    # Lockscreen (set as active img100.jpg; fall back to wallpaper)
    $ls = $null
    foreach ($n in @("lockscreen.jpg","lockscreen.png","img100.jpg")) { $t = Join-Path $packDir $n; if (Test-Path $t) { $ls = $t; break } }
    if (-not $ls -and $wp) { $ls = $wp }
    if ($ls) {
        $dst = "$mountDir\Windows\Web\Screen"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        Copy-IntoImage $ls "$dst\img100.jpg" | Out-Null
        if (Test-Path "$dst\img100.jpg") { $applied += "Lockscreen (img100.jpg)" } else { $skipped += "Lockscreen" }
    } else { $skipped += "Lockscreen (none in pack)" }

    # User picture
    $up = $null
    foreach ($n in @("user.png","user.jpg","account.png")) { $t = Join-Path $packDir $n; if (Test-Path $t) { $up = $t; break } }
    if ($up) {
        $dst = "$mountDir\ProgramData\Microsoft\User Account Pictures"
        if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        foreach ($pn in @("user.png","user-32.png","user-40.png","user-48.png","user-192.png","guest.png")) { Copy-IntoImage $up "$dst\$pn" | Out-Null }
        $applied += "User picture"
    } else { $skipped += "User picture (none in pack)" }

    # Sounds
    $soundsDir = Join-Path $packDir "sounds"
    if (Test-Path $soundsDir) {
        $dst = "$mountDir\Windows\Media"; if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $sc = 0
        Get-ChildItem $soundsDir -Filter *.wav -EA SilentlyContinue | ForEach-Object { if (Copy-IntoImage $_.FullName "$dst\$($_.Name)") { $sc++ } }
        if ($sc -gt 0) { $applied += "Sounds ($sc)" } else { $skipped += "Sounds" }
    } else { $skipped += "Sounds (no sounds\ folder)" }

    # Cursors
    $cursorsDir = Join-Path $packDir "cursors"
    if (Test-Path $cursorsDir) {
        $dst = "$mountDir\Windows\Cursors"; if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $cc = 0
        Get-ChildItem $cursorsDir -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.cur','.ani' } | ForEach-Object { if (Copy-IntoImage $_.FullName "$dst\$($_.Name)") { $cc++ } }
        if ($cc -gt 0) { $applied += "Cursors ($cc)" } else { $skipped += "Cursors" }
    } else { $skipped += "Cursors (no cursors\ folder)" }

    # Fonts
    $fontsDir = Join-Path $packDir "fonts"
    if (Test-Path $fontsDir) {
        $dst = "$mountDir\Windows\Fonts"; if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        $fc = 0
        Get-ChildItem $fontsDir -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.ttf','.otf','.ttc' } | ForEach-Object { if (Copy-IntoImage $_.FullName "$dst\$($_.Name)") { $fc++ } }
        if ($fc -gt 0) { $applied += "Fonts ($fc)" } else { $skipped += "Fonts" }
    } else { $skipped += "Fonts (no fonts\ folder)" }

    # Theme files (.theme + .msstyles) staged into Resources\Themes
    $themeSrc = Join-Path $packDir "themes"
    $themeFileName = $null
    if (Test-Path $themeSrc) {
        $dst = "$mountDir\Windows\Resources\Themes"; if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
        & robocopy.exe $themeSrc $dst /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
        $themeFile = Get-ChildItem $themeSrc -Recurse -Filter *.theme -EA SilentlyContinue | Select-Object -First 1
        if ($themeFile) { $themeFileName = $themeFile.Name; $applied += "Theme files ($themeFileName)" } else { $skipped += "Theme (.theme not found in themes\)" }
    } else { $skipped += "Theme (no themes\ folder)" }

    # ===== 2. Stage first-boot tools =====
    $stageRoot = "$mountDir\ProgramData\ThemePack"
    if (-not (Test-Path $stageRoot)) { New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null }
    $toolsSrc = Join-Path $packDir "tools"
    $toolEntries = @()   # each: @{ File=; Args=; Desc= }
    if ($manifest -and $manifest.tools) {
        foreach ($t in $manifest.tools) {
            $tf = Join-Path $packDir ([string]$t.file)
            if (Test-Path $tf) {
                $leaf = Split-Path $tf -Leaf
                Copy-Item $tf "$stageRoot\$leaf" -Force -EA SilentlyContinue
                $toolEntries += @{ File=$leaf; Args=([string]$t.args); Desc=([string]$t.desc) }
            } else { Write-Host "  [!] Tool listed in manifest not found, skipping: $($t.file)" -ForegroundColor Yellow }
        }
    } elseif (Test-Path $toolsSrc) {
        Get-ChildItem $toolsSrc -File -EA SilentlyContinue | Where-Object { $_.Extension -in '.exe','.msi','.cmd','.bat' } | ForEach-Object {
            Copy-Item $_.FullName "$stageRoot\$($_.Name)" -Force -EA SilentlyContinue
            $a = if ($_.Extension -eq '.msi') { "/qn /norestart" } else { "/S" }
            $toolEntries += @{ File=$_.Name; Args=$a; Desc=$_.BaseName }
        }
    }

    # ===== 3. Generate first-boot scripts =====
    $armTheme = ($themeFileName -or $wp)

    # ApplyTheme.cmd runs in USER context at first logon (armed via HKLM RunOnce)
    if ($armTheme) {
        $applyLines = @('@echo off')
        if ($wp) {
            $applyLines += 'reg add "HKCU\Control Panel\Desktop" /v Wallpaper /t REG_SZ /d "C:\Windows\Web\Wallpaper\Windows\img0.jpg" /f'
            $applyLines += 'reg add "HKCU\Control Panel\Desktop" /v WallpaperStyle /t REG_SZ /d "10" /f'
            $applyLines += 'RUNDLL32.EXE USER32.DLL,UpdatePerUserSystemParameters 1, True'
        }
        if ($themeFileName) {
            $applyLines += 'start "" "C:\Windows\Resources\Themes\' + $themeFileName + '"'
            $applyLines += 'timeout /t 8 /nobreak >nul'
            $applyLines += 'taskkill /im SystemSettings.exe /f >nul 2>&1'
        }
        $applyLines += 'del "%~f0" >nul 2>&1'
        [System.IO.File]::WriteAllText("$stageRoot\ApplyTheme.cmd", ($applyLines -join "`r`n"), (New-Object System.Text.ASCIIEncoding))
    }

    # Body actions for SetupComplete (run as SYSTEM, pre-logon)
    $bodyLines = @()
    foreach ($te in $toolEntries) {
        $bodyLines += 'echo Installing ' + $te.Desc + ' ...'
        $bodyLines += '"%TP%\' + $te.File + '" ' + $te.Args
    }
    if ($armTheme) {
        $bodyLines += 'reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v ApplyThemePack /t REG_SZ /d "C:\ProgramData\ThemePack\ApplyTheme.cmd" /f'
    }
    if ($manifest -and $manifest.firstBootScript) {
        $fb = Join-Path $packDir ([string]$manifest.firstBootScript)
        if (Test-Path $fb) { Copy-Item $fb "$stageRoot\extra.cmd" -Force -EA SilentlyContinue; $bodyLines += 'call "%TP%\extra.cmd"' }
    }

    $setupScriptsDir = "$mountDir\Windows\Setup\Scripts"
    if (-not (Test-Path $setupScriptsDir)) { New-Item -ItemType Directory -Path $setupScriptsDir -Force | Out-Null }
    $scPath = "$setupScriptsDir\SetupComplete.cmd"
    if ($bodyLines.Count -gt 0) {
        if (Test-Path $scPath) {
            # Append without clobbering existing post-setup work
            $existing = (Get-Content $scPath -Raw).TrimEnd()
            $merged = $existing + "`r`n`r`nREM === ThemePack additions ===`r`nset TP=C:\ProgramData\ThemePack`r`n" + ($bodyLines -join "`r`n") + "`r`n"
            [System.IO.File]::WriteAllText($scPath, $merged, (New-Object System.Text.ASCIIEncoding))
        } else {
            $full = @('@echo off','set TP=C:\ProgramData\ThemePack') + $bodyLines + @('exit /b 0')
            [System.IO.File]::WriteAllText($scPath, ($full -join "`r`n"), (New-Object System.Text.ASCIIEncoding))
        }
    }

    # ===== Report =====
    Write-Host "`n  =======================================" -ForegroundColor Cyan
    Write-Host "    Themed Edition staged: $packName" -ForegroundColor Cyan
    Write-Host "  =======================================" -ForegroundColor Cyan
    foreach ($a in $applied) { Write-Host "  [OK] $a" -ForegroundColor Green }
    foreach ($s in $skipped) { Write-Host "  [-] $s" -ForegroundColor DarkGray }
    Write-Host ""
    if ($toolEntries.Count -gt 0) {
        Write-Host "  First-boot installers wired into SetupComplete.cmd:" -ForegroundColor Cyan
        foreach ($te in $toolEntries) { Write-Host "    - $($te.File) $($te.Args)  ($($te.Desc))" -ForegroundColor White }
    } else {
        Write-Host "  [!] No theming tools were staged. The window chrome / Start menu look will NOT" -ForegroundColor Yellow
        Write-Host "      change without a theme enabler (e.g. SecureUxTheme) + a target-compatible" -ForegroundColor Yellow
        Write-Host "      .msstyles. Add them to the pack's tools\ folder (see _TEMPLATE\README.md)." -ForegroundColor Yellow
    }
    if ($themeFileName) { Write-Host "  Theme '$themeFileName' will be applied at first user logon." -ForegroundColor Green }
    Write-Host "`n  Build the ISO (main menu option 5) to finish. Always test in a VM first." -ForegroundColor DarkGray
    LW "Themed edition staged: $packName (assets=$($applied.Count), tools=$($toolEntries.Count), theme=$themeFileName)"
}
