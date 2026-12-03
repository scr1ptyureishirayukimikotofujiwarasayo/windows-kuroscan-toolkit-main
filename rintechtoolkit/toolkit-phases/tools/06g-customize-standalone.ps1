# tools/06g-customize-standalone.ps1 -- Apply customizations to any ISO without manual mounting
# Automates: extract ISO -> mount WIM -> apply change -> commit -> rebuild ISO

function Mount-StandaloneISO {
    param([string]$isoPath, [string]$workFolder)
    New-Item -ItemType Directory -Path $workFolder -Force | Out-Null
    $isoExtract = Join-Path $workFolder "iso"
    $rwMount    = Join-Path $workFolder "mount"
    New-Item -ItemType Directory -Path $isoExtract, $rwMount -Force | Out-Null

    Write-Host "  Extracting ISO..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $isoPath -PassThru
    if (-not $m) { Write-Host "  [!] Failed to mount ISO" -ForegroundColor Red; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "  [!] Failed to get drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoPath | Out-Null; Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null; return $null }
    & robocopy.exe "${d}:\" $isoExtract /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $isoPath | Out-Null

    Get-ChildItem $isoExtract -Recurse -EA SilentlyContinue | ForEach-Object {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null

    $wim = Join-Path $isoExtract "sources\install.wim"
    $esd = Join-Path $isoExtract "sources\install.esd"
    if (-not (Test-Path $wim) -and -not (Test-Path $esd)) {
        Write-Host "  [!] No install.wim/esd found in ISO" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    if ((Test-Path $esd) -and -not (Test-Path $wim)) {
        Write-Host "  Converting ESD to WIM (index 1)..." -ForegroundColor DarkGray
        $eInfo = & dism /get-wiminfo /wimfile:$esd /english 2>&1 | Out-String
        $editions = @()
        $eIdx = 0
        foreach ($l in ($eInfo -split "`n")) {
            if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
            if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
        }
        $chosenIdx = 1
        if ($editions.Count -gt 1) {
            Write-Host "  Multiple editions found:" -ForegroundColor Cyan
            $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
            $pick = Read-Host "  Select edition index (default: 1)"
            $pick = $pick.Trim()
            if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $chosenIdx = [int]$pick }
        }
        dism /Export-Image /SourceImageFile:$esd /SourceIndex:$chosenIdx /DestinationImageFile:$wim /Compress:max /CheckIntegrity 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "  [!] ESD conversion may have failed" -ForegroundColor Yellow; EL "Standalone: ESD conversion exit: $LASTEXITCODE" "WARN" }
    }

    $targetIdx = 1
    $eInfo = & dism /get-wiminfo /wimfile:$wim /english 2>&1 | Out-String
    $editions = @()
    $eIdx = 0
    foreach ($l in ($eInfo -split "`n")) {
        if ($l -match 'Index\s*:\s*(\d+)') { $eIdx = [int]$matches[1] }
        if ($l -match 'Name\s*:\s*(.+)' -and $eIdx) { $editions += [PSCustomObject]@{Index=$eIdx; Name=$matches[1].Trim()}; $eIdx = 0 }
    }
    if ($editions.Count -gt 1) {
        Write-Host "  Multiple editions found:" -ForegroundColor Cyan
        $editions | ForEach-Object { Write-Host "    $($_.Index). $($_.Name)" -ForegroundColor White }
        $pick = Read-Host "  Select edition (default: 1)"
        $pick = $pick.Trim()
        if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $editions.Count) { $targetIdx = [int]$pick }
    }

    Write-Host "  Mounting WIM (index $targetIdx)..." -ForegroundColor DarkGray
    dism /mount-image /imagefile:$wim /index:$targetIdx /mountdir:$rwMount 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$rwMount\Windows")) {
        Write-Host "  [!] Failed to mount WIM (exit: $LASTEXITCODE)" -ForegroundColor Red
        Remove-Item $workFolder -Recurse -Force -EA SilentlyContinue | Out-Null
        return $null
    }
    return @{ IsoDir=$isoExtract; MountDir=$rwMount; WimPath=$wim; Index=$targetIdx; WorkFolder=$workFolder }
}

function Commit-StandaloneISO {
    param([hashtable]$ctx)
    Write-Host "  Saving changes to WIM..." -ForegroundColor DarkGray
    dism /unmount-image /mountdir:$($ctx.MountDir) /commit 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [!] Failed to commit (exit: $LASTEXITCODE)" -ForegroundColor Red
        EL "Standalone customize: commit failed exit: $LASTEXITCODE" "ERROR"
        dism /unmount-image /mountdir:$($ctx.MountDir) /discard 2>&1 | Out-Null
        return $false
    }
    Write-Host "  [OK] Changes saved." -ForegroundColor Green
    return $true
}

function Build-StandaloneISO {
    param([hashtable]$ctx, [string]$sourceIsoPath)
    $wb = Get-Command oscdimg.exe -EA SilentlyContinue
    $od = if ($wb) { $wb.Source } else {
        $pfx86 = if (${env:ProgramFiles(x86)}) { ${env:ProgramFiles(x86)} } else { "${env:ProgramFiles} (x86)" }
        $odc = Join-Path $pfx86 "Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
        if (Test-Path $odc) { $odc } else {
            $alt = Join-Path $scriptDir "oscdimg.exe"
            if (Test-Path $alt) { $alt } else { $null }
        }
    }
    if (-not $od) { return $false }

    $outName = [System.IO.Path]::GetFileNameWithoutExtension($sourceIsoPath)
    $outputIso = Join-Path (Split-Path $sourceIsoPath -Parent) "${outName}_custom.iso"
    $efs = Join-Path $ctx.IsoDir "boot\etfsboot.com"
    $efy = Join-Path $ctx.IsoDir "efi\Microsoft\boot\efisys.bin"
    $bootData = ""
    $label = if ($outName.Length -gt 32) { $outName.Substring(0,32) } else { $outName }
    if ((Test-Path $efs) -and (Test-Path $efy)) {
        $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
    } elseif (Test-Path $efs) {
        $bootData = "-bootdata:1#p0,e,b$efs"
    }
    Write-Host "  Building ISO..." -ForegroundColor DarkGray
    $oscOpts = @('-m','-o','-h','-u2', "-l$label", $ctx.IsoDir, $outputIso)
    if ($bootData) { $oscOpts = @($bootData) + $oscOpts }
    & $od @oscOpts 2>&1 | Out-Null
    if (Test-Path $outputIso) {
        $size = [math]::Round((Get-Item $outputIso).Length/1MB,1)
        Write-Host "  [OK] $outputIso ($size MB)" -ForegroundColor Green
        LW "Built customized ISO: $outputIso ($size MB)"
        return $true
    }
    EL "Standalone customize: ISO build failed" "ERROR"
    return $false
}

# =========================================== Individual customization tools ===========================================

function Invoke-StandaloneWallpaper {
    Write-Host "`n  Set Desktop Wallpaper (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Applies a custom wallpaper to any Windows ISO automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $imgFile = Pick-File "Select wallpaper image" "Images (*.jpg;*.png;*.bmp)|*.jpg;*.png;*.bmp"
    if (-not $imgFile) { return }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $wpDir = Join-Path $ctx.MountDir "Windows\Web\Wallpaper\Windows"
        if (-not (Test-Path $wpDir)) { New-Item -ItemType Directory -Path $wpDir -Force | Out-Null }
        $dest = Join-Path $wpDir "img0.jpg"
        $ext = [System.IO.Path]::GetExtension($imgFile).ToLower()
        $ok = $false
        if ($ext -eq ".jpg" -or $ext -eq ".jpeg") {
            $ok = Copy-IntoImage $imgFile $dest
        } else {
            $ok = Convert-ImageToJpg $imgFile $dest
        }
        if ($ok) {
            Get-ChildItem $wpDir -Filter "img0.*" -EA SilentlyContinue | Where-Object { $_.Extension -ne ".jpg" } | ForEach-Object { Remove-Item $_.FullName -Force -EA SilentlyContinue }
            Set-DefaultUserWallpaper $ctx.MountDir | Out-Null
            Write-Host "  [OK] Wallpaper set (img0.jpg)" -ForegroundColor Green
        } else {
            Write-Host "  [!] Could not apply wallpaper" -ForegroundColor Red
            EL "Standalone wallpaper: copy/conversion failed" "WARN"
            return
        }

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
                Write-Host "      Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
            }
        } else {
            Write-Host "  The source ISO's WIM has been modified." -ForegroundColor DarkGray
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneLockscreen {
    Write-Host "`n  Set Lockscreen Wallpaper (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Applies a custom lockscreen image to any Windows ISO automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $imgFile = Pick-File "Select lockscreen image" "Images (*.jpg;*.png;*.bmp)|*.jpg;*.png;*.bmp"
    if (-not $imgFile) { return }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $lsDir = Join-Path $ctx.MountDir "Windows\Web\Screen"
        if (-not (Test-Path $lsDir)) { New-Item -ItemType Directory -Path $lsDir -Force | Out-Null }
        $dest = Join-Path $lsDir "img100.jpg"
        $ext = [System.IO.Path]::GetExtension($imgFile).ToLower()
        $ok = $false
        if ($ext -eq ".jpg" -or $ext -eq ".jpeg") {
            $ok = Copy-IntoImage $imgFile $dest
        } else {
            $ok = Convert-ImageToJpg $imgFile $dest
        }
        if ($ok) {
            Get-ChildItem $lsDir -Filter "img100.*" -EA SilentlyContinue | Where-Object { $_.Extension -ne ".jpg" } | ForEach-Object { Remove-Item $_.FullName -Force -EA SilentlyContinue }
            Write-Host "  [OK] Lockscreen set (img100.jpg)" -ForegroundColor Green
            $sp = Read-Host "  Disable Windows Spotlight to force this lock screen? [Y/n]"
            if ($sp -ne 'n' -and $sp -ne 'N') {
                Disable-LockScreenSpotlight $ctx.MountDir | Out-Null
                Write-Host "  [OK] Spotlight disabled" -ForegroundColor Green
            }
        } else {
            Write-Host "  [!] Could not apply lockscreen" -ForegroundColor Red
            return
        }

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneOEMBranding {
    Write-Host "`n  OEM Branding (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Sets OEM logo and manufacturer name in any Windows ISO automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }

    $branded = $false
    $logoFile = Pick-File "Select OEM logo" "Images (*.png;*.bmp)|*.png;*.bmp"
    $orgName = Read-Host "OEM/Organization name (Enter=skip)"
    $orgName = $orgName.Trim()
    $orgName = $orgName -replace '["&|<>%]', ''

    if (-not $logoFile -and -not $orgName) {
        Write-Host "  Nothing to do (no logo or name provided)." -ForegroundColor DarkGray
        return
    }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        if ($logoFile) {
            $od = Join-Path $ctx.MountDir "Windows\System32\OOBE\info"
            if (-not (Test-Path $od)) { New-Item -ItemType Directory -Path $od -Force | Out-Null }
            $odDef = Join-Path $od "default"
            if (-not (Test-Path $odDef)) { New-Item -ItemType Directory -Path $odDef -Force | Out-Null }
            Copy-IntoImage $logoFile (Join-Path $od "logo.png") | Out-Null
            Copy-IntoImage $logoFile (Join-Path $od "logo.bmp") | Out-Null
            Copy-IntoImage $logoFile (Join-Path $odDef "logo.png") | Out-Null
            Write-Host "  [OK] Logo applied" -ForegroundColor Green
            $branded = $true
        }

        if ($orgName) {
            $hiveLoaded = $false
            reg query HKLM\zT_S 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) {
                reg load HKLM\zT_S "$($ctx.MountDir)\Windows\System32\config\SOFTWARE" 2>&1 | Out-Null
                $hiveLoaded = ($LASTEXITCODE -eq 0)
            } else { $hiveLoaded = $true }
            if ($hiveLoaded) {
                reg add "HKLM\zT_S\Microsoft\Windows\CurrentVersion\OEMInformation" /v "Manufacturer" /t REG_SZ /d $orgName /f 2>&1 | Out-Null
                reg add "HKLM\zT_S\Microsoft\Windows NT\CurrentVersion" /v "RegisteredOwner" /t REG_SZ /d $orgName /f 2>&1 | Out-Null
                reg unload HKLM\zT_S 2>&1 | Out-Null
                Write-Host "  [OK] Organization: $orgName" -ForegroundColor Green
                $branded = $true
            } else {
                EL "Standalone OEM: registry load failed" "WARN"
                Write-Host "  [!] Could not set OEM name (registry load failed). Logo may still apply." -ForegroundColor Yellow
            }
        }

        if ($branded) {
            if (-not (Commit-StandaloneISO $ctx)) { return }
            $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
            if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
                if (-not (Build-StandaloneISO $ctx $isoPath)) {
                    Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
                }
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneFileInject {
    Write-Host "`n  Inject File into ISO (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Copies a file to any path inside the Windows image automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $srcFile = Pick-File "Select file to inject" "All files (*.*)|*.*"
    if (-not $srcFile) { return }

    Write-Host "`n  Where inside the image should this file go?" -ForegroundColor DarkGray
    Write-Host "  Examples: Windows\Setup\Scripts\SetupComplete.cmd" -ForegroundColor DarkGray
    Write-Host "           Users\Default\Desktop\Readme.txt" -ForegroundColor DarkGray
    Write-Host "           Windows\Web\Wallpaper\mywallpaper.jpg" -ForegroundColor DarkGray
    $destRel = Read-Host "`n  Destination path (relative to image root)"
    $destRel = $destRel.Trim().TrimStart('\')
    if (-not $destRel) {
        Write-Host "  No destination specified." -ForegroundColor Yellow
        return
    }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $destFull = Join-Path $ctx.MountDir $destRel
        $ok = Copy-IntoImage $srcFile $destFull
        if ($ok) {
            Write-Host "  [OK] Injected: $destRel" -ForegroundColor Green
        } else {
            Write-Host "  [!] Could not inject file" -ForegroundColor Red
            return
        }

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneAutounattend {
    Write-Host "`n  Create autounattend.xml (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Places autounattend.xml at the ISO root -- does NOT require WIM mounting.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }

    $u = Read-Host "Account name (default: User)"
    if ([string]::IsNullOrWhiteSpace($u)) { $u = "User" }
    $p = Read-Host "Password (Enter=blank)"
    $cn = Read-Host "Computer name (default: CustomPC)"
    if ([string]::IsNullOrWhiteSpace($cn)) { $cn = "CustomPC" }
    $fullyUnattend = Read-Host "Fully unattended setup? (skip EULA, OOBE screens) [y/N]"
    $skipUserOOBE = if ($fullyUnattend -match '^[yY](es)?$') { "true" } else { "false" }
    $hideEULA = if ($fullyUnattend -match '^[yY](es)?$') { "true" } else { "false" }

    $u  = [System.Security.SecurityElement]::Escape($u)
    $cn = [System.Security.SecurityElement]::Escape($cn)
    $p  = [System.Security.SecurityElement]::Escape($p)

    # Detect arch from WIM without mounting
    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    New-Item -ItemType Directory -Path $tempWork -Force | Out-Null
    $isoExtract = Join-Path $tempWork "iso"
    New-Item -ItemType Directory -Path $isoExtract -Force | Out-Null

    Write-Host "  Extracting ISO to place autounattend.xml..." -ForegroundColor DarkGray
    $m = Mount-DiskImage -ImagePath $isoPath -PassThru
    if (-not $m) { Write-Host "  [!] Failed to mount ISO" -ForegroundColor Red; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    $d = $null
    for ($i=0; $i -lt 5; $i++) { $d = ($m | Get-Volume).DriveLetter; if ($d) { break }; Start-Sleep -Milliseconds 200 }
    if (-not $d) { Write-Host "  [!] Failed to get drive letter" -ForegroundColor Red; Dismount-DiskImage -ImagePath $isoPath | Out-Null; Remove-Item $tempWork -Recurse -Force | Out-Null; return }
    & robocopy.exe "${d}:\" $isoExtract /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
    Dismount-DiskImage -ImagePath $isoPath | Out-Null

    Get-ChildItem $isoExtract -Recurse -EA SilentlyContinue | ForEach-Object {
        if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    } | Out-Null

    $procArch = "amd64"
    $wim = Join-Path $isoExtract "sources\install.wim"
    if (Test-Path $wim) {
        $arch = Get-WimArchitecture $wim 1
        if ($arch) { $procArch = $arch }
    }

    $pwBlock = if ($p) { "<Password><Value>$p</Value><PlainText>true</PlainText></Password>" } else { "" }

    $xml = '<?xml version="1.0" encoding="utf-8"?>' + "`r`n" +
    '<unattend xmlns="urn:schemas-microsoft-com:unattend">' + "`r`n" +
    '    <settings pass="oobeSystem">' + "`r`n" +
    '        <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="' + $procArch + '" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">' + "`r`n" +
    '            <OOBE>' + "`r`n" +
    '                <SkipUserOOBE>' + $skipUserOOBE + '</SkipUserOOBE>' + "`r`n" +
    '                <HideOnlineAccountScreens>true</HideOnlineAccountScreens>' + "`r`n" +
    '                <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>' + "`r`n" +
    '                <HideLocalAccountScreen>false</HideLocalAccountScreen>' + "`r`n" +
    '                <HideEULAPage>' + $hideEULA + '</HideEULAPage>' + "`r`n" +
    '                <NetworkLocation>Home</NetworkLocation>' + "`r`n" +
    '            </OOBE>' + "`r`n" +
    '            <UserAccounts>' + "`r`n" +
    '                <LocalAccounts>' + "`r`n" +
    '                    <LocalAccount wcm:action="add">' + "`r`n" +
    '                        <Name>' + $u + '</Name>' + "`r`n" +
    '                        <DisplayName>' + $u + '</DisplayName>' + "`r`n" +
    '                        <Group>Administrators</Group>' + "`r`n" +
    '                        ' + $pwBlock + "`r`n" +
    '                    </LocalAccount>' + "`r`n" +
    '                </LocalAccounts>' + "`r`n" +
    '            </UserAccounts>' + "`r`n" +
    '        </component>' + "`r`n" +
    '    </settings>' + "`r`n" +
    '    <settings pass="specialize">' + "`r`n" +
    '        <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="' + $procArch + '" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">' + "`r`n" +
    '            <ComputerName>' + $cn + '</ComputerName>' + "`r`n" +
    '        </component>' + "`r`n" +
    '    </settings>' + "`r`n" +
    '</unattend>'

    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText((Join-Path $isoExtract "autounattend.xml"), $xml, $utf8NoBom)
    Write-Host "  [OK] autounattend.xml placed at ISO root" -ForegroundColor Green

    $rebuild = Read-Host "`n  Rebuild ISO now? [Y/n]"
    if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
        $wb = Get-Command oscdimg.exe -EA SilentlyContinue
        $od = if ($wb) { $wb.Source } else {
            $pfx86 = if (${env:ProgramFiles(x86)}) { ${env:ProgramFiles(x86)} } else { "${env:ProgramFiles} (x86)" }
            $odc = Join-Path $pfx86 "Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
            if (Test-Path $odc) { $odc } else {
                $alt = Join-Path $scriptDir "oscdimg.exe"
                if (Test-Path $alt) { $alt } else { $null }
            }
        }
        if ($od) {
            $outName = [System.IO.Path]::GetFileNameWithoutExtension($isoPath)
            $outputIso = Join-Path (Split-Path $isoPath -Parent) "${outName}_unattend.iso"
            $efs = Join-Path $isoExtract "boot\etfsboot.com"
            $efy = Join-Path $isoExtract "efi\Microsoft\boot\efisys.bin"
            $bootData = ""
            $label = if ($outName.Length -gt 32) { $outName.Substring(0,32) } else { $outName }
            if ((Test-Path $efs) -and (Test-Path $efy)) {
                $bootData = "-bootdata:2#p0,e,b$efs#pEF,e,b$efy"
            } elseif (Test-Path $efs) {
                $bootData = "-bootdata:1#p0,e,b$efs"
            }
            Write-Host "  Building ISO..." -ForegroundColor DarkGray
            $oscOpts = @('-m','-o','-h','-u2', "-l$label", $isoExtract, $outputIso)
            if ($bootData) { $oscOpts = @($bootData) + $oscOpts }
            & $od @oscOpts 2>&1 | Out-Null
            if (Test-Path $outputIso) {
                $size = [math]::Round((Get-Item $outputIso).Length/1MB,1)
                Write-Host "  [OK] $outputIso ($size MB)" -ForegroundColor Green
                LW "Built autounattend ISO: $outputIso ($size MB)"
            } else {
                Write-Host "  [!] ISO build failed." -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [!] oscdimg not found. autounattend.xml was placed in the ISO." -ForegroundColor Yellow
            Write-Host "      Load it via Source menu and Build to create the final ISO." -ForegroundColor DarkGray
        }
    } else {
        Write-Host "  autounattend.xml placed in the ISO. Load it via Source menu and Build." -ForegroundColor DarkGray
    }

    Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    Write-Host "`n  [OK] autounattend.xml created" -ForegroundColor Green
    Write-Host "[!] Passwords are stored in plaintext. Do not share the ISO with untrusted parties." -ForegroundColor Yellow
}

function Invoke-StandaloneUserPicture {
    Write-Host "`n  Set User Account Picture (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Replaces default user/guest avatars in any Windows ISO automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $imgFile = Pick-File "Select user picture" "Images (*.png;*.jpg)|*.png;*.jpg"
    if (-not $imgFile) { return }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $ud = Join-Path $ctx.MountDir "ProgramData\Microsoft\User Account Pictures"
        if (-not (Test-Path $ud)) { New-Item -ItemType Directory -Path $ud -Force | Out-Null }
        $copied = 0
        @("user.png","user-32.png","user-40.png","user-48.png","user-192.png","guest.png") | ForEach-Object {
            $dest = Join-Path $ud $_
            if (Copy-IntoImage $imgFile $dest) { $copied++ }
        }
        if ($copied -gt 0) {
            Write-Host "  [OK] User picture set ($copied files)" -ForegroundColor Green
            Write-Host "  [NOTE] Same source image used for all size variants. Use a square image >= 200x200px." -ForegroundColor Yellow
        } else {
            Write-Host "  [!] Could not copy user picture" -ForegroundColor Red
            return
        }

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneTheme {
    Write-Host "`n  Add Custom Theme (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Copies a .theme file into any Windows ISO and sets it as default.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $themeFile = Pick-File "Select .theme file" "Theme files (*.theme)|*.theme"
    if (-not $themeFile) { return }

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $td = Join-Path $ctx.MountDir "Windows\Resources\Themes"
        if (-not (Test-Path $td)) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
        $themeLeaf = Split-Path $themeFile -Leaf
        $dest = Join-Path $td $themeLeaf
        Copy-IntoImage $themeFile $dest | Out-Null
        if (-not (Test-Path $dest)) {
            Write-Host "  [!] Theme copy failed" -ForegroundColor Red
            return
        }
        Write-Host "  [OK] Theme added to image" -ForegroundColor Green

        $mk = Read-Host "  Set this theme as the active default for new users? [Y/N]"
        if ($mk -match '^[yY]') {
            $themeOsPath = "C:\Windows\Resources\Themes\$themeLeaf"
            if (Set-DefaultThemeActive $ctx.MountDir $themeOsPath) {
                Write-Host "  [OK] Theme set as default; applies at first user logon" -ForegroundColor Green
            } else {
                Write-Host "  [!] Could not set theme active (hive load failed)" -ForegroundColor Yellow
            }
        }

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneSoundScheme {
    Write-Host "`n  Add Sound Scheme (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Copies .wav files into any Windows ISO automatically.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $sndFolder = Pick-Folder "Select folder with .wav files"
    if (-not $sndFolder) { return }

    $wavFiles = @(Get-ChildItem -LiteralPath $sndFolder -Filter *.wav -EA SilentlyContinue)
    if ($wavFiles.Count -eq 0) {
        Write-Host "  No .wav files found in selected folder." -ForegroundColor Yellow
        return
    }
    Write-Host "  Found $($wavFiles.Count) .wav file(s)" -ForegroundColor DarkGray

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        $mediaDir = Join-Path $ctx.MountDir "Windows\Media"
        if (-not (Test-Path $mediaDir)) { New-Item -ItemType Directory -Path $mediaDir -Force | Out-Null }
        $sc = 0
        $failed = @()
        foreach ($f in $wavFiles) {
            $dest = Join-Path $mediaDir $f.Name
            if (Copy-IntoImage $f.FullName $dest) { $sc++ } else {
                EL "Standalone sound copy failed: $($f.Name)" "WARN"
                $failed += $f.Name
            }
        }
        if ($failed.Count -gt 0) {
            Write-Host "  [!] $($failed.Count) file(s) failed: $($failed -join ', ')" -ForegroundColor Yellow
        }
        Write-Host "  [OK] $sc sound(s) copied" -ForegroundColor Green

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}

function Invoke-StandaloneFolderMerge {
    Write-Host "`n  Merge Folder into ISO (No Mount Required)" -ForegroundColor Cyan
    Write-Host "  Copies an entire folder's contents into the Windows image root.`n" -ForegroundColor DarkGray
    Write-Host "  Useful for pre-placing files, scripts, or portable apps.`n" -ForegroundColor DarkGray

    $isoPath = Pick-File "Select target Windows ISO" "ISO files (*.iso)|*.iso"
    if (-not $isoPath) { return }
    $srcFolder = Pick-Folder "Select folder to merge into the ISO"
    if (-not $srcFolder) { return }

    Write-Host "  Merging: $srcFolder" -ForegroundColor DarkGray

    $tempWork = Join-Path $env:TEMP "isoCustom_$(Get-Random)"
    $ctx = Mount-StandaloneISO -isoPath $isoPath -workFolder $tempWork
    if (-not $ctx) { return }

    try {
        & robocopy.exe $srcFolder $($ctx.MountDir) /E /COPY:DAT /R:1 /W:1 /MT:4 /NFL /NDL /NP 2>&1 | Out-Null
        if ($LASTEXITCODE -ge 8) {
            Write-Host "  [!] Some files may not have copied (robocopy exit: $LASTEXITCODE)" -ForegroundColor Yellow
            EL "Standalone folder merge: robocopy exit $LASTEXITCODE" "WARN"
        }
        Write-Host "  [OK] Folder merged into image" -ForegroundColor Green

        if (-not (Commit-StandaloneISO $ctx)) { return }
        $rebuild = Read-Host "`n  Rebuild ISO? [Y/n]"
        if ($rebuild -ne 'n' -and $rebuild -ne 'N') {
            if (-not (Build-StandaloneISO $ctx $isoPath)) {
                Write-Host "  [!] oscdimg not found. The source ISO's WIM has been modified." -ForegroundColor Yellow
            }
        }
    } finally {
        Remove-Item $tempWork -Recurse -Force -EA SilentlyContinue | Out-Null
    }
}
