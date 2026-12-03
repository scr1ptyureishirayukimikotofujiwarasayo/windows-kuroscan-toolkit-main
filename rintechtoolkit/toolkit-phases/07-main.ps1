# =========================================== MAIN LOOP ===========================================
if (-not (Test-Path $script:workRoot)) {
    New-Item -ItemType Directory -Path $script:workRoot -Force | Out-Null
}

# --- Headless Recipe Mode ---
if ($script:headlessMode -and $script:recipeFile) {
    Write-Host "Running in headless mode with recipe: $script:recipeFile" -ForegroundColor Cyan
    try {
        $recipe = Get-Content $script:recipeFile -Raw | ConvertFrom-Json
        if (-not $recipe) { Write-Host "[!] Failed to parse recipe JSON." -ForegroundColor Red; Exit 1 }

        $buildTriggered = $false

        # 1. Load source
        if ($recipe.source) {
            if ($recipe.source.isoPath) { $script:isoFile = $recipe.source.isoPath }
            if ($recipe.source.edition) { $script:winEdition = [string]$recipe.source.edition }
            if ($recipe.source.outputName) { $script:outputISO = $recipe.source.outputName }
            if (-not (Load-Source)) { Write-Host "[!] Source load failed." -ForegroundColor Red; Exit 1 }
        }

        # 2. Execute operations in order
        if ($recipe.operations) {
            foreach ($op in $recipe.operations) {
                $type = $op.type
                Write-Host "`n[Recipe] $type..." -ForegroundColor DarkGray
                switch ($type) {
                    "integrateUpdates" {
                        if ($op.path -and (Test-Path $op.path)) {
                            $files = @(Get-ChildItem -Path "$($op.path)\*" -Include *.msu,*.cab -Recurse -EA SilentlyContinue)
                            foreach ($uf in $files) {
                                Write-Host "  Update: $(Split-Path $uf -Leaf)" -ForegroundColor DarkGray
                                dism "/image:$mountDir" /Add-Package "/PackagePath:$($uf.FullName)" /NoRestart 2>&1 | Out-Null
                            }
                        }
                    }
                    "integrateDrivers" {
                        if ($op.path -and (Test-Path $op.path)) {
                            dism "/image:$mountDir" /Add-Driver "/driver:$($op.path)" /recurse /ForceUnsigned 2>&1 | Out-Null
                        }
                    }
                    "removeAppX" {
                        $op.packages | ForEach-Object {
                            try { dism "/image:$mountDir" /Remove-ProvisionedAppxPackage "/PackageName:$_" 2>&1 | Out-Null } catch { EL "Headless AppX remove failed: $_" "WARN" }
                        }
                    }
                    "removePackage" {
                        $op.packages | ForEach-Object {
                            dism "/image:$mountDir" /Remove-Package "/PackageName:$_" 2>&1 | Out-Null
                        }
                    }
                    "removePackagePreset" {
                        $presetPath = "$scriptDir\presets\$($op.name).txt"
                        if (Test-Path $presetPath) {
                            $rawLines = Get-Content $presetPath
                            foreach ($rawLine in $rawLines) {
                                $line = $rawLine.Trim()
                                if ($line -and ($line -notmatch '^\s*#')) {
                                    dism "/image:$mountDir" /Remove-Package "/PackageName:$line" 2>&1 | Out-Null
                                }
                            }
                        } else { EL "Headless: preset not found: $($op.name)" "WARN" }
                    }
                    "applyTweaks" {
                        $script:headlessTweakNames = $op.names
                        Invoke-CustomizeTweaks_Headless
                    }
                    "configureServices" {
                        $script:headlessServicePresets = $op.presets
                        Invoke-CustomizeServices_Headless
                    }
                    "disableTasks" {
                        if ($op.names) { $script:headlessTaskNames = $op.names }; Invoke-CustomizeTasks_Headless
                    }
                    "autounattend" {
                        $u = if ($op.account) { $op.account } else { "User" }
                        $cn = if ($op.computer) { $op.computer } else { "CustomPC" }
                        $p = if ($op.password) { $op.password } else { "" }
                        $unattended = if ($op.unattended) { "true" } else { "false" }
                        $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
    <settings pass="oobeSystem">
        <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <OOBE><SkipUserOOBE>$unattended</SkipUserOOBE><HideOnlineAccountScreens>true</HideOnlineAccountScreens><HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE><HideLocalAccountScreen>false</HideLocalAccountScreen><HideEULAPage>$unattended</HideEULAPage><NetworkLocation>Home</NetworkLocation></OOBE>
            <UserAccounts><LocalAccounts><LocalAccount wcm:action="add"><Name>$u</Name><DisplayName>$u</DisplayName><Group>Administrators</Group>$(if($p){"<Password><Value>$p</Value><PlainText>true</PlainText></Password>"}else{""})</LocalAccount></LocalAccounts></UserAccounts>
        </component>
    </settings>
    <settings pass="specialize"><component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"><ComputerName>$cn</ComputerName></component></settings>
</unattend>
"@
                        $utf8 = New-Object System.Text.UTF8Encoding $false
                        [System.IO.File]::WriteAllText((Join-Path $destDir "autounattend.xml"), $xml, $utf8)
                    }
                    "postSetup" {
                        if ($op.script -and (Test-Path $op.script)) {
                            $mode = if ($op.mode) { $op.mode } else { "SetupComplete" }
                            if ($mode -eq "SetupComplete") {
                                $d = "$mountDir\Windows\Setup\Scripts"
                                if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
                                Copy-Item $op.script "$d\SetupComplete.cmd" -Force
                            } elseif ($mode -eq "RunOnce") {
                                $destName = Split-Path $op.script -Leaf
                                $d = "$mountDir\Windows\Setup\Scripts"
                                if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
                                Copy-Item $op.script "$d\$destName" -Force
                                reg load HKLM\zT_S "$mountDir\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
                                $cmd = "C:\Windows\Setup\Scripts\$destName"
                                reg add "HKLM\zT_S\Microsoft\Windows\CurrentVersion\RunOnce" /v "ToolkitRunOnce" /t REG_SZ /d $cmd /f 2>&1 | Out-Null
                                reg unload HKLM\zT_S 2>&1 | Out-Null
                            }
                        }
                    }
                    "save" { Save-Image -NoConfirm; $buildTriggered = $false }
                    "build" {
                        if (-not $buildTriggered) { Build-ISO; $buildTriggered = $true }
                    }
                }
            }
        }

        if (-not $buildTriggered) { Build-ISO }
        Write-Host "`n[OK] Recipe completed." -ForegroundColor Green
        LW "Headless recipe completed: $script:recipeFile"
        Exit 0
    } catch {
        Write-Host "[!] Recipe execution failed: $_" -ForegroundColor Red
        EL "Headless recipe error: $_" "ERROR"
        Exit 1
    }
}
$firstRun = $true
try {
:main while ($true) {
    $vn = if ($winVer) { Get-WinName $winVer } else { "" }
    if ($imageMounted) {
        $status = "Image: MOUNTED ($vn Index $sourceIndex, Build $build)  [Ready - use Integrate / Remove / Customize]"
    } elseif ($sourceLoaded) {
        if ($isWIM) { $status = "Source: LOADED ($vn Build $build, not mounted)  [Mount first via Source menu]" }
        else { $status = "Source: LOADED ($vn, non-WIM)  [Build ISO when ready]" }
    } else {
        $status = "No source loaded  [Start here - select option 1]"
    }
    Write-Host "`n  [$status]" -ForegroundColor DarkGray

    # Guided first-run hint
    if ($firstRun -and -not $sourceLoaded) {
        Write-Host "`n  ============================================================" -ForegroundColor Yellow
        Write-Host "    WELCOME! Quick workflow:" -ForegroundColor Yellow
        Write-Host "    1. Source  -> Load your Windows ISO" -ForegroundColor White
        Write-Host "    2. Integrate / Remove / Customize -> Modify the image" -ForegroundColor White
        Write-Host "    3. Build   -> Save changes and create bootable ISO" -ForegroundColor White
        Write-Host "    For detailed instructions, see USAGE.md" -ForegroundColor DarkGray
        Write-Host "  ============================================================" -ForegroundColor Yellow
        $firstRun = $false
    }

    # Contextual next-step hint
    if ($sourceLoaded -and -not $imageMounted -and $isWIM) {
        Write-Host "  [TIP] Image loaded but not mounted. Select option 1 (Source) to remount." -ForegroundColor DarkGray
    }
    if ($imageMounted) {
        Write-Host "  [TIP] Image is mounted. You can now use options 2-5 to modify it." -ForegroundColor DarkGray
    }

    $c = Show-Menu "Main Menu" @("Source (load ISO)","Integrate (add updates/drivers/features)","Remove (uninstall packages)","Customize (visuals/wallpaper/OEM/autounattend)","Build ISO (save changes + create ISO)","Tools (WIM manager/USB/health)","Exit")
    switch ($c) {
        "1" { $firstRun = $false; Load-Source }
        "2" { Menu-Integrate }
        "3" { Menu-Remove }
        "4" { Menu-Customize }
        "5" { Build-ISO }
        "6" { Menu-Tools }
        "7" {
            if ($imageMounted) {
                Write-Host "`n  [!] Your image is still mounted with un-saved modifications!" -ForegroundColor Red
                Write-Host "      Exiting now will DISCARD every change you made this session." -ForegroundColor Yellow
                Write-Host "      Go back and use option 5 (Build ISO) to commit and package your changes." -ForegroundColor Yellow
                $ynExit = Read-Host "`n  Exit anyway and discard ALL changes? [y/N]"
                if ($ynExit -notmatch '^[yY](es)?$') { continue }
            }
            Write-Host "Exiting." -ForegroundColor Cyan; break main
        }
        "B" { Write-Host "  Already at the main menu." -ForegroundColor DarkGray }
    }
}
} finally {
# Cleanup - safely handle mounted images before deleting work directory
$tempDir = $script:workRoot
$markerFile = Join-Path $tempDir '.toolkit_marker'
if (Test-Path $markerFile) {
    if ($imageMounted) {
        Write-Host "[!] Image still mounted -- discarding before cleanup..." -ForegroundColor Yellow
        EL "Work dir cleanup: image was still mounted, discarding" "WARN"
        try {
            & dism /unmount-image /mountdir:"$($script:mountDir)" /discard 2>&1 | Out-Null
            Start-Sleep -Seconds 2
        } catch {
            EL "Failed to discard mount during cleanup: $_" "ERROR"
        }
    }
    Remove-Item $markerFile -Force -EA SilentlyContinue
    Write-Host "`nCleaning up work directory..." -ForegroundColor DarkGray
    Remove-Item $tempDir -Recurse -Force -EA SilentlyContinue | Out-Null
}
}
Write-Host "`nCheck ErrorLogs\ for logs." -ForegroundColor DarkGray
Write-Host "Press Enter to exit..."; Read-Host
