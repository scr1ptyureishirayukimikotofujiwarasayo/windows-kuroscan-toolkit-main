Write-Log -msg "Checking required files"

$script:OscdimgPath = "$scriptDirectory\tools\oscdimg"
$script:Oscdimg = "$script:OscdimgPath\oscdimg.exe"

if ($outputISO) {
    $ISOFileName = [System.IO.Path]::GetFileNameWithoutExtension($outputISO)
    $ISOFileName = ($ISOFileName -replace '[<>:"/\\|?*\x00-\x1F\s]', '').Trim()
} else {
    do {
        $ISOFileName = Read-Host -Prompt "`nEnter the name for the ISO file (without extension)"
    $ISOFileName = ($ISOFileName -replace '[<>:"/\\|?*\x00-\x1F]', '').Trim()
        if ([string]::IsNullOrWhiteSpace($ISOFileName)) {
            Write-Warning "Filename is empty or invalid. Please enter a valid name."
        }
    } while ([string]::IsNullOrWhiteSpace($ISOFileName))
}
$ISOFile = Join-Path -Path $scriptDirectory -ChildPath "$ISOFileName.iso"
Write-Log -msg "ISO file name set to: $ISOFileName.iso"

# oscdimg is the only ISO backend (IMAPI2FS was removed), so -useOscdimg no would build nothing.
if (-not $DoUseOscdimg) {
    if ($DoUseOscdimg -eq $false) {
        Write-Host "`n[WARN] -useOscdimg no: an ISO cannot be built without oscdimg. Using oscdimg anyway." -ForegroundColor Yellow
        Write-Log -msg "DoUseOscdimg was disabled but oscdimg is required to build the ISO - enabling it"
    }
    $DoUseOscdimg = $true
}

if ($DoUseOscdimg) {
    if (-not (Test-Path -Path $script:Oscdimg)) {
        # Check common ADK installation paths before attempting download
        $adkSearchPaths = @(
            "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe",
            "${env:ProgramFiles}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe",
            "${env:ProgramFiles(x86)}\Windows Kits\11\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"
        )
        foreach ($adkPath in $adkSearchPaths) {
            if (Test-Path $adkPath) {
                Write-Log -msg "Found oscdimg.exe in ADK: $adkPath"
                New-Item -ItemType Directory -Path $script:OscdimgPath -Force 2>&1 | Out-Null
                Copy-Item -Path $adkPath -Destination $script:Oscdimg -Force
                Write-Log -msg "Copied oscdimg.exe from ADK to tools folder"
                break
            }
        }
    }

    if (-not (Test-Path -Path $script:Oscdimg)) {
        Write-Log -msg "Oscdimg.exe not found at '$script:Oscdimg'"
        Write-Host "`nOscdimg.exe not found. Trying to download..." -ForegroundColor Cyan

        Test-InternetConnection | Out-Null

        $ADKfolder = "$scriptDirectory\ADKDownload"
        $CabFileName = "5d984200acbde182fd99cbfbe9bad133.cab"
        $ExtractedFileName = "fil720cc132fbb53f3bed2e525eb77bdbc1"

        New-Item -ItemType Directory -Path $script:OscdimgPath -Force 2>&1 | Write-Log
        New-Item -ItemType Directory -Path $ADKfolder -Force 2>&1 | Write-Log

        $downloadOk = $false
        # Resolve the fwlink via HttpWebRequest (Invoke-WebRequest -MaximumRedirection 0 leaves
        # $_.Exception.Response as $null on PS 5.1, so the Location header must be read directly).
        $redirectLocation = $null
        try {
            $adkReq = [System.Net.HttpWebRequest]::Create("https://go.microsoft.com/fwlink/?linkid=2290227")
            $adkReq.AllowAutoRedirect = $false
            $adkReq.Method = "GET"
            $adkReq.Timeout = 20000
            $adkResp = $adkReq.GetResponse()
            try { $redirectLocation = $adkResp.Headers["Location"] } finally { $adkResp.Close() }
        } catch {
            Write-Log -msg "ADK redirect resolution failed: $_"
        }
        Write-Log -msg "Redirect URL resolved: '$redirectLocation'"
        if ($redirectLocation) {
            $BaseURL = $redirectLocation.TrimEnd('/') + "/"
            $CabURL = $BaseURL + "Installers/$CabFileName"
            $CabFilePath = "$ADKfolder\$CabFileName"
            Write-Log -msg "Downloading CAB from: $CabURL"
            try {
                Invoke-WebRequest -Uri $CabURL -OutFile $CabFilePath -UseBasicParsing -ErrorAction Stop
                Write-Log -msg "Extracting CAB file..."
                expand.exe -F:* $CabFilePath $ADKfolder 2>&1 | Write-Log
                $ExtractedFilePath = "$ADKfolder\$ExtractedFileName"
                $FinalFilePath = "$($script:OscdimgPath)\oscdimg.exe"
                if (Test-Path $ExtractedFilePath) {
                    Move-Item -Path $ExtractedFilePath -Destination $FinalFilePath -Force 2>&1 | Write-Log
                    Write-Host "Oscdimg.exe downloaded successfully" -ForegroundColor Green
                    Write-Log -msg "Oscdimg.exe placed in: $($script:OscdimgPath)"
                    $downloadOk = $true
                } else {
                    Write-Log -msg "Error: Extracted file not found in CAB"
                }
            } catch {
                Write-Log -msg "CAB download failed: $_"
            }
        } else {
            Write-Log -msg "Unable to resolve ADK download redirect URL (no Location header)"
        }
        if (-not $downloadOk) {
            Write-Host "Error: Failed to download oscdimg.exe" -ForegroundColor Red
            Write-Host "Install the Windows ADK Deployment Tools to get oscdimg.exe." -ForegroundColor Yellow
            Write-Log -msg "Failed to download oscdimg. ISO build will be unavailable."
            # No fallback — IMAPI2FS was removed as it was never implemented.
            # Users must place oscdimg.exe manually or install ADK Deployment Tools.
            $script:DoUseOscdimg = $false
        }
    }

    if (-not (Test-Path -Path $script:Oscdimg)) {
        Write-Host "oscdimg.exe not found and download failed." -ForegroundColor Red
        Write-Host "Install the Windows ADK Deployment Tools or place oscdimg.exe in:" -ForegroundColor Yellow
        Write-Host "  $($script:OscdimgPath)" -ForegroundColor Yellow
        Write-Log -msg "FATAL: oscdimg.exe unavailable, cannot build ISO"
        throw "oscdimg.exe not available"
    }
}

if ($DoUseOscdimg) {
    Write-Host ("`n[INFO] Generating ISO...") -ForegroundColor Cyan
    Write-Host "  This may take a few minutes" -ForegroundColor DarkGray
    Write-Log -msg "Generating ISO using OSCDIMG"
    Write-Progress -Activity "Creating ISO" -Status "Building ISO with oscdimg..." -PercentComplete 60
    try {
        $etfsbootPath = "$destinationPath\boot\etfsboot.com"
        $efisysPath = "$destinationPath\efi\Microsoft\boot\efisys.bin"
        $missingBoot = @()
        if (-not (Test-Path $etfsbootPath)) { $missingBoot += "BIOS boot (etfsboot.com)" }
        if (-not (Test-Path $efisysPath)) { $missingBoot += "EFI boot (efisys.bin)" }
        if ($missingBoot.Count -gt 0) {
            Write-Host "  [FATAL] Boot files missing from ISO extraction: $($missingBoot -join ', ')" -ForegroundColor Red
            Write-Host "  The ISO extraction may be incomplete. ISO will NOT be bootable." -ForegroundColor Red
            Write-Log -msg "FATAL: Missing boot files: $($missingBoot -join ', ')"
            throw "Missing boot files: $($missingBoot -join ', ')"
        }
        # oscdimg bootdata spec does NOT support quoted paths -- the embedded " chars are
        # treated by CommandLineToArgvW as argument delimiters, splitting the -bootdata
        # value into multiple separate arguments.  Use bare paths; oscdimg does not need
        # quotes here because it receives the string as a single argument element.
        $bootData = "2#p0,e,b$etfsbootPath#pEF,e,b$efisysPath"
        Write-Log -msg "Boot data set: $bootData"

        $oscdimgArgs = @(
            "-bootdata:$bootData",
            "-m",
            "-o",
            "-h",
            "-u2",
            "-udfver102",
            "-l$ISOFileName",
            "`"$destinationPath`"",
            "`"$ISOFile`""
        )

        Write-Log -msg "OSCDIMG command: $($script:Oscdimg) $($oscdimgArgs -join ' ')"
        $oscdimgProcess = Start-Process -FilePath "$($script:Oscdimg)" -ArgumentList $oscdimgArgs -PassThru -Wait -NoNewWindow

        if ($oscdimgProcess.ExitCode -eq 0) {
            Write-Host "ISO creation successful" -ForegroundColor Green
            Write-Log -msg "ISO successfully created with exit code 0"
            Write-Progress -Activity "Creating ISO" -Status "ISO created successfully" -PercentComplete 100
        } else {
            Write-Warning "ISO creation finished with errors"
            Write-Log -msg "OSCDIMG exited with code: $($oscdimgProcess.ExitCode)"
            Write-Progress -Activity "Creating ISO" -Status "ISO created with warnings" -PercentComplete 100
        }
    }
    catch {
        Write-Log -msg "Failed to generate ISO with exit code: $_"
    }
}

