# 05-menu-customize.ps1 — Customize menu router
# Implementations split into toolkit-phases/customize/ for AI editing efficiency.

. "$PSScriptRoot\customize\05a-visuals.ps1"
. "$PSScriptRoot\customize\05b-config.ps1"
. "$PSScriptRoot\customize\05c-tweaks.ps1"
. "$PSScriptRoot\customize\05d-services.ps1"
. "$PSScriptRoot\customize\05e-tasks.ps1"
. "$PSScriptRoot\customize\05f-transform.ps1"
. "$PSScriptRoot\customize\05g-themeedition.ps1"

# Validate that critical tweak functions loaded successfully
if (-not (Get-Command Invoke-CustomizeTweaks -ErrorAction SilentlyContinue)) {
    Write-Host "[!] Failed to load tweaks engine (05c-tweaks.ps1). Check for syntax errors." -ForegroundColor Red
}

function Invoke-AddBrowser {
    if (-not $imageMounted) { Write-Host "Mount an image first (Source -> load ISO)." -ForegroundColor Yellow; return }
    if (-not $isWIM) { Write-Host "Add browser requires a WIM-based ISO." -ForegroundColor Yellow; return }
    if (-not (Get-Command Pick-File -ErrorAction SilentlyContinue)) { Write-Host "Pick-File helper is unavailable." -ForegroundColor Red; return }

    $src = Pick-File "Select browser installer (.exe or .msi)" "Installers (*.exe;*.msi)|*.exe;*.msi"
    if (-not $src) { Write-Host "No file selected." -ForegroundColor Yellow; return }

    $installerDir = Join-Path $mountDir "Windows\Setup\Scripts\BrowserInstallers"
    if (-not (Test-Path $installerDir)) { New-Item -ItemType Directory -Path $installerDir -Force | Out-Null }
    $leaf = Split-Path $src -Leaf
    $dest = Join-Path $installerDir $leaf
    if (Test-Path $dest) { Unlock-ImagePath $dest | Out-Null }
    try {
        Copy-Item -LiteralPath $src -Destination $dest -Force -ErrorAction Stop
    } catch {
        try { Copy-IntoImage $src $dest | Out-Null } catch { Write-Host "[!] Failed to copy installer: $_" -ForegroundColor Red; EL "Invoke-AddBrowser copy failed: $_" "ERROR"; return }
    }
    if (-not (Test-Path $dest)) { Write-Host "[!] Installer was not copied." -ForegroundColor Red; return }

    $setupScripts = Join-Path $mountDir "Windows\Setup\Scripts"
    if (-not (Test-Path $setupScripts)) { New-Item -ItemType Directory -Path $setupScripts -Force | Out-Null }
    $scPath = Join-Path $setupScripts "SetupComplete.cmd"
    $installCmd = if ($leaf -like "*.msi") {
        "msiexec /i `"%WINDIR%\Setup\Scripts\BrowserInstallers\$leaf`" /qn /norestart"
    } else {
        "`"%WINDIR%\Setup\Scripts\BrowserInstallers\$leaf`" /S"
    }
    try {
        $silentArgs = Read-Host "Silent install arguments (press Enter to use the default above)"
    } catch { $silentArgs = "" }
    if ($silentArgs) { if ($leaf -notlike "*.msi") { $installCmd = "`"%WINDIR%\Setup\Scripts\BrowserInstallers\$leaf`" $silentArgs" } }

    if (Test-Path $scPath) {
        $existing = Get-Content $scPath -Raw -ErrorAction SilentlyContinue
        if ($existing -match [regex]::Escape($leaf)) {
            Write-Host "  [OK] Browser installer already wired into SetupComplete.cmd" -ForegroundColor Green
            LW "Add browser: installer $leaf already present in SetupComplete.cmd"
            return
        }
    } else {
        "@echo off`r`n" | Out-File $scPath -Encoding ASCII
    }
    Add-Content -Path $scPath -Value "start /wait $installCmd"
    Write-Host "`n[OK] Browser installer bundled -> $installerDir" -ForegroundColor Green
    Write-Host "    First-boot installer wired into SetupComplete.cmd" -ForegroundColor DarkGray
    LW "Add browser: bundled $leaf and wired SetupComplete.cmd"
}

function Menu-Customize {
    while ($true) {
        $c = Show-Menu "Customize" @(
            "Desktop wallpaper",
            "Lockscreen wallpaper",
            "User account picture",
            "Sound scheme (.wav)",
            "Custom theme (.theme)",
            "OEM branding (logo + name)",
            "Look swapper (donor ISO visuals)",
            "Inject files/scripts (choose destination)",
            "Custom files merge (Custom folder)",
            "Create autounattend.xml",
            "System Tweaks (privacy, performance, UI)",
            "Services Configuration (startup types)",
            "Scheduled Tasks (disable telemetry tasks)",
            "Post-Setup Scripts (run after install)",
            "Visual Transformation (apply theme pack)",
            "Themed Edition Builder (first-boot: themes + shell + assets)",
            "Add browser (bundle installer, installs at first boot)"
        )
        switch ($c) {
            { $_ -in '1','2','3','4','5','6','7','8','9' } {
                if (-not $isWIM) { Write-Host "This option requires a WIM-based ISO. Non-WIM ISOs (XP/2003) are not supported here." -ForegroundColor Yellow; break }
                Invoke-CustomizeVisuals $c
            }
            "10"                                           { Invoke-CustomizeConfig $c }
            "11"                                           { Invoke-CustomizeTweaks }
            "12"                                           { Invoke-CustomizeServices }
            "13"                                           { Invoke-CustomizeTasks }
            "14"                                           { Invoke-CustomizePostSetup }
            "15"                                           { Invoke-CustomizeTransform }
            "16"                                           { Invoke-ThemedEdition }
            "17"                                           { Invoke-AddBrowser }
            "B"                                            { return }
        }
    }
}
