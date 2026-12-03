# Comment out the package don't wanna remove
$appxPatternsToRemove = @(
    # --- Original packages ---
    "Microsoft.Microsoft3DViewer*",
    "Microsoft.WindowsAlarms*",
    "Microsoft.BingNews*",
    "Microsoft.BingSearch*",
    "Microsoft.BingWeather*",
    "Windows.CBSPreview*",
    "Clipchamp.Clipchamp*",
    "Microsoft.549981C3F5F10*",
    "MicrosoftWindows.CrossDevice*",
    "Microsoft.Windows.DevHome*",
    "MicrosoftCorporationII.MicrosoftFamily*",
    "Microsoft.WindowsFeedbackHub*",
    "Microsoft.GetHelp*",
    "Microsoft.Getstarted*",
    "Microsoft.WindowsCommunicationsapps*",
    "Microsoft.WindowsMaps*",
    "Microsoft.MixedReality.Portal*",
    "Microsoft.ZuneMusic*",
    "Microsoft.MicrosoftOfficeHub*",
    "Microsoft.Office.OneNote*",
    "Microsoft.OutlookForWindows*",
    "Microsoft.MSPaint*",
    "Microsoft.People*",
    "Microsoft.Windows.PeopleExperienceHost*",
    "Microsoft.YourPhone*",
    "Microsoft.PowerAutomateDesktop*",
    "MicrosoftCorporationII.QuickAssist*",
    "Microsoft.SkypeApp*",
    "Microsoft.MicrosoftStickyNotes*",
    "Microsoft.MicrosoftSolitaireCollection*",
    "MicrosoftTeams*",
    "MSTeams*",
    "Microsoft.Windows.Teams*",
    "Microsoft.Todos*",
    "Microsoft.ZuneVideo*",
    "Microsoft.Wallet*",
    "Microsoft.GamingApp*",
    "Microsoft.XboxApp*",
    "Microsoft.XboxGameOverlay*",
    "Microsoft.XboxGamingOverlay*",
    "Microsoft.XboxSpeechToTextOverlay*",
    "Microsoft.Xbox.TCUI*",
    # --- Additional AppX bloat ---
    "Microsoft.BingTranslator*",
    # "Microsoft.DesktopAppInstaller*",    # REMOVES winget (Windows Package Manager) - comment to keep CLI package manager
    "Microsoft.StorePurchaseApp*",
    "Microsoft.WebMediaExtensions*",
    "Microsoft.WebpImageExtension*",
    "Microsoft.Windows.Photos*",
    "Microsoft.WindowsCamera*",
    "Microsoft.ScreenSketch*",             # In Win11 this IS the Snipping Tool - primary screenshot utility
    "Microsoft.HEIFImageExtension*",
    "Microsoft.VP9VideoExtensions*",
    "Microsoft.MPEG2VideoExtension*",
    "Microsoft.RawImageExtension*",
    "Microsoft.WebExperience*",
    # "Microsoft.Windows.Search*",       # CRITICAL: Removing this breaks Start Menu & file search entirely
    # "Microsoft.Windows.AssignedAccessLockApp*",  # Kiosk/assigned-access system component; removing can break multi-app kiosk
    "Microsoft.Windows.Calling*",
    "Microsoft.Windows.CapturePicker*",
    "Microsoft.Windows.NarratorQuickStart*",
    "Microsoft.Windows.ParentalControls*",
    "Microsoft.Windows.Print3D*",
    "Microsoft.Windows.SecureAssessmentBrowser*",
    "Microsoft.Windows.XGpuEjectDialog*",
    "Microsoft.Advertising.Xaml*",
    "Microsoft.Services.Store.Engagement*",
    "Microsoft.MicrosoftJournal*",
    # CRITICAL: Removing OOBE/SetupFlow/CloudExperienceHost will break initial setup.
    # These are intentionally kept to ensure the ISO installs correctly.
    # "Microsoft.Windows.OOBENetworkCaptivePortal*",
    # "Microsoft.Windows.OOBENetworkConnectionFlow*",
    # "Microsoft.Windows.SetupFlow*",
    # "Microsoft.Windows.CloudExperienceHost*",
    "Microsoft.PPIProjection*",
    "Microsoft.MicrosoftEdge.Stable*",
    "Microsoft.MicrosoftEdgeDevToolsClient*",
    # "Microsoft.Win32WebViewHost*",   # CRITICAL: WebView2 runtime - breaks Store, Office, Teams, hundreds of apps
    "Microsoft.Windows.Apprep.ChxApp*",      # NOTE: Removes SmartScreen file-dialog protection layer
    "Microsoft.ECApp*",                      # NOTE: Eye Control - accessibility feature
    "Microsoft.AV1VideoExtension*",
    "Microsoft.AVCEncoderVideoExtension*",
    "Microsoft.HEVCVideoExtension*",
    "Microsoft.DolbyAudioExtensions*"
)

$capabilitiesToRemove = @(
    "Browser.InternetExplorer*",
    # "Internet-Explorer*",                    # Duplicate of Browser.InternetExplorer* above - one is sufficient
    # "App.StepsRecorder*",                    # Also removed as WindowsPackage below
    # "App.Support.QuickAssist*",              # Also removed as WindowsPackage below
    "Language.Handwriting~~~$langCode*",
    "Language.OCR~~~$langCode*",
    "Language.Speech~~~$langCode*",
    "Language.TextToSpeech~~~$langCode*",
    "Microsoft.Windows.WordPad*",
    # "MathRecognizer*",                       # Also removed as WindowsPackage below
    "Microsoft.Windows.PowerShell.ISE*",
    "App.WirelessDisplay.Connect*",
    # "Hello.Face*",         # CAUTION: Removing breaks biometric (face) login; can crash login UI with IR hardware
    # "OneCoreUAP.OneSync*",       # CRITICAL: Breaks Mail, Calendar, People sync entirely
    # "OpenSSH.Client*",               # OpenSSH is fully kept (comment corrected - no WindowsPackage entry exists)
    # CAUTION: The patterns below catch ALL languages, not just the detected one.
    # If multi-language support is needed, comment these out (language-specific ones above suffice).
    # "Language.Handwriting*",
    # "Language.OCR*",
    # "Language.Speech*",
    # "Language.TextToSpeech*",
    # "Print.Fax.Scan*",                    # Must stay in sync with Print-Fax-Scan-Feature commented below
    "Print.Management.Console*",
    # "Microsoft.Windows.Notepad.System*",    # CAUTION: Removes system Notepad - no .txt file handler for older builds
    # "Xps.Viewer*",                           # Removes XPS document viewer support
    "App.Print3D*",
    "Media.WindowsMediaPlayer*"
)
$windowsPackagesToRemove = @(
    "Microsoft-Windows-InternetExplorer-Optional-Package*",
    "Microsoft-Windows-LanguageFeatures-Handwriting-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-OCR-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-Speech-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-TextToSpeech-$langCode-Package*",
    "Microsoft-Windows-Wallpaper-Content-Extended-FoD-Package*",
    "Microsoft-Windows-WordPad-FoD-Package*",
    "Microsoft-Windows-MediaPlayer-Package*",
    "Microsoft-Windows-TabletPCMath-Package*",
    "Microsoft-Windows-StepsRecorder-Package*",
    "Microsoft-Windows-QuickAssist-Package*",
    "Microsoft-Windows-PowerShell-ISE-FOD-Package*",
    "Microsoft-Windows-Printing-PMCPPC-FoD-Package*",
    "Microsoft-Windows-Printing-WFS-FoD-Package*",
    # "Microsoft-Windows-Notepad-FoD-Package*",     # Win10 only, harmless if missing
    # "Microsoft-Windows-MSPaint-FoD-Package*",      # Win10 only, harmless if missing
    # "Microsoft-Windows-Hello-Face-Package*",    # CAUTION: Removes biometric login support; can crash login UI
    "Microsoft-Windows-Xps-Xps-Viewer-Package*",
    # "Microsoft-Windows-Print-Fax-Scan-Feature-Package*",  # CRITICAL: Core print subsystem engine - comment to keep printing
    # CRITICAL: Removing SMB1Deprecation RE-ENABLES SMBv1 (WannaCry vector). DO NOT remove.
    # "Microsoft-Windows-SMB1Deprecation-Package*",
    # "Microsoft-Windows-VBSCRIPT*",                   # CAUTION: Breaks enterprise apps, printer drivers, legacy installers
    # "Microsoft-Windows-Legacy-Components-OC-WOW64-Package*",  # CAUTION: Breaks 32-bit app compatibility
    "Microsoft-Windows-DirectoryServices-ADAM-Client-Package*"
)

# ============================================================
# MICRO MODE: Append additional aggressive removal targets
# ============================================================
if ($DoMicroMode) {
    Write-Host "`n[MICRO MODE - ADDITIONAL REMOVALS]" -ForegroundColor Yellow
    Write-Host "  Micro Mode will ALSO remove:" -ForegroundColor Yellow
    Write-Host "  - Print/Fax/Scan support" -ForegroundColor Yellow
    Write-Host "  - VBScript (breaks printer drivers)" -ForegroundColor Yellow
    Write-Host "  - 32-bit application support" -ForegroundColor Yellow
    Write-Host "  These are PERMANENT removals!" -ForegroundColor Yellow
    
    if (-not (Get-Confirmation -Question "Continue with Micro Mode removal?" -DefaultValue $false)) {
        Write-Host "Micro Mode cancelled. Reverting aggressive options to safe defaults." -ForegroundColor Cyan
        $DoMicroMode = $false
        $choseAggressive = $false
        $DoDefenderRemove = $false
        $DoWidgetsRemove = $false
        $DoWinUpdateDisable = $false
        $DoHyperVRemove = $false
        $DoExtremeDebloat = $false
        $DoTaskCleanup = $false
        $DoWinSxSCleanup = $false
        $DoOOBEBypass = $false
        Write-Log -msg "User declined Micro Mode aggressive removals - reset dangerous cascaded options"
    } else {
        Write-Log -msg "User confirmed Micro Mode - aggressive component removals enabled"
    }
}

if ($DoMicroMode) {
    $appxPatternsToRemove += @(
        "Microsoft.DesktopAppInstaller*",     # winget - removed in Micro mode
        "Microsoft.StorePurchaseApp*",
        "Microsoft.WebMediaExtensions*",
        "Microsoft.Windows.AssignedAccessLockApp*",
        "Microsoft.Windows.SecureAssessmentBrowser*"
    )
    $capabilitiesToRemove += @(
        "Hello.Face*",
        "OneCoreUAP.OneSync*",
        "OpenSSH.Client*",
        "Xps.Viewer*",
        "Print.Fax.Scan*",                    # WARNING: Removes all printing/scanning capability
        "MathRecognizer*",
        # Aggressive: ALL language handwriting/OCR/speech/tts (not just detected)
        "Language.Handwriting*",
        "Language.OCR*",
        "Language.Speech*",
        "Language.TextToSpeech*"
    )
    $windowsPackagesToRemove += @(
        "Microsoft-Windows-Hello-Face-Package*",
        "Microsoft-Windows-Print-Fax-Scan-Feature-Package*",  # CAUTION: Breaks printer drivers
        "Microsoft-Windows-VBSCRIPT*",                        # CAUTION: Breaks printers and legacy apps
        "Microsoft-Windows-Legacy-Components-OC-WOW64-Package*",  # CAUTION: All 32-bit apps broken
        "Microsoft-Windows-Notepad-FoD-Package*",
        "Microsoft-Windows-MSPaint-FoD-Package*",
        "Microsoft-Windows-MediaPlayer-Package*"
    )
    Write-Log -msg "Micro Mode: appended additional aggressive removal targets"
}
# ============================================================
# ULTRA MICRO MODE: retired.
# The Ultra Micro tier (isodebloater-phases\08c-ultra.ps1: WinSxS, DriverStore,
# NGEN, MUI stripping) was never wired into isoDebloater.ps1's phase list and
# has been removed as dead code. Use Micro Mode or custom CLI params instead.
# ============================================================

function Remove-Packages {
    param( [string[]]$Patterns, [string]$SectionTitle, [string]$PackageType, [string]$MountPath, [int]$StartIndex = 1, [int]$TotalCount, [int]$StatusColumn )

    # Package configurations
    $config = @{
        'AppX' = @{
            GetCommand = { Get-ProvisionedAppxPackage -Path $MountPath }
            FilterProperty = 'PackageName'
            RemoveCommand = { param($item) Remove-ProvisionedAppxPackage -Path $MountPath -PackageName $item.PackageName }
            LogPrefix = 'AppX package'
        }
        'Capability' = @{
            GetCommand = { Get-WindowsCapability -Path $MountPath }
            FilterProperty = 'Name'
            RemoveCommand = { param($item) Remove-WindowsCapability -Path $MountPath -Name $item.Name }
            LogPrefix = 'capability'
        }
        'WindowsPackage' = @{
            GetCommand = { Get-WindowsPackage -Path $MountPath }
            FilterProperty = 'PackageName'
            RemoveCommand = { param($item) Remove-WindowsPackage -Path $MountPath -PackageName $item.PackageName }
            LogPrefix = 'Windows package'
        }
    }
    if ($SectionTitle) {
        Write-Host "`n$SectionTitle" -ForegroundColor Cyan
        Write-Log -msg $SectionTitle
        Write-Host "  Press [S] at any time to skip remaining items in this section" -ForegroundColor DarkGray
    }

    $cfg = $config[$PackageType]
    $filterProp = $cfg.FilterProperty

    Start-SkipWatcher "$SectionTitle package removal"
    $script:SkipRequested = $false

    # CACHE: Fetch all packages/capabilities ONCE instead of per-pattern
    Write-Host "  [Caching] Enumerating all $PackageType items (one-time query)..." -ForegroundColor DarkGray
    Write-Log -msg "Remove-Packages: caching full $PackageType list"
    $allItems = @()
    try {
        $allItems = @(& $cfg.GetCommand)
        Write-Log -msg "Remove-Packages: cached $($allItems.Count) $PackageType items"
        # Persist AppX list globally so later phases (services, defender) avoid repeat DISM queries
        if ($PackageType -eq 'AppX') {
            $script:cachedAppxPackages  = $allItems
            $script:cachedAppxMountPath = $MountPath
            Write-Log -msg "Remove-Packages: AppX list stored in global cache"
        }
    }
    catch {
        Write-Log -msg "Remove-Packages: failed to cache $PackageType items: $_"
        Write-ErrorLog -Message "Failed to enumerate ${PackageType}: $_" -Level "ERROR" -Source "Remove-$PackageType"
        Stop-SkipWatcher
        return
    }

    $totalProcessed = 0

    for ($i = 0; $i -lt $Patterns.Count; $i++) {
        if ((Should-Skip)) {
            Write-Host "  [SKIPPED] Remaining $($Patterns.Count - $i) $PackageType items" -ForegroundColor Yellow
            Write-Log -msg "SKIPPED: $($Patterns.Count - $i) $PackageType items (user requested)"
            Write-ErrorLog -Message "$PackageType removal: $($Patterns.Count - $i) items skipped by user" -Level "SKIP" -Source $PackageType
            break
        }
        $pattern = $Patterns[$i]
        $displayName = $pattern.TrimEnd('*')
        $counter = "[{0}/{1}]" -f ($StartIndex + $i), $TotalCount
        $initialOutput = "  $counter $displayName"
        $percent = if ($Patterns.Count -gt 0) { [math]::Floor(($i / $Patterns.Count) * 100) } else { 0 }

        Write-Progress -Activity "Removing $PackageType" -Status "$displayName ($($i+1)/$($Patterns.Count))" -PercentComplete $percent

        Write-Host $initialOutput -NoNewline
        try {
            # Filter from CACHED list instead of calling DISM again
            $items = @($allItems | Where-Object { $_.$filterProp -like $pattern })
            $itemsRemoved = 0
            foreach ($item in $items) {
                if ((Should-Skip)) { break }
                try {
                    & $cfg.RemoveCommand $item 2>&1 | Write-Log
                    $itemsRemoved++
                }
                catch {
                    $itemName = $item.$filterProp
                    Write-Log -msg "Removing $($cfg.LogPrefix) $itemName failed: $_"
                    Write-ErrorLog -Message "Removing $($cfg.LogPrefix) $itemName failed: $_" -Level "WARN" -Source $PackageType
                }
            }

            $padding = [math]::Max(0, $StatusColumn - $initialOutput.Length)
            $spaces = ' ' * $padding
            if ($itemsRemoved -gt 0) { Write-Host "$spaces[REMOVED]" -ForegroundColor Green }
            else { Write-Host "$spaces[NOT FOUND]" -ForegroundColor Yellow }
        }
        catch {
            Write-Log -msg "Failed to remove $PackageType matching '$pattern': $_"
            Write-ErrorLog -Message "Failed to process $PackageType '$pattern': $_" -Level "ERROR" -Source "Remove-$PackageType"
            $padding = [math]::Max(0, $StatusColumn - $initialOutput.Length)
            Write-Host "$(' ' * $padding)[ERROR]" -ForegroundColor Red
        }
        $totalProcessed++
    }
    Write-Progress -Activity "Removing $PackageType" -Completed
    Stop-SkipWatcher
}

$allPatterns = $appxPatternsToRemove + $capabilitiesToRemove + $windowsPackagesToRemove
$maxLength = ($allPatterns | ForEach-Object { $_.TrimEnd('*').Length } | Measure-Object -Maximum).Maximum
$statusColumn = $maxLength + 18

# Remove AppX Packages
if ($DoAppxRemove) {
    Remove-Packages -Patterns $appxPatternsToRemove -SectionTitle "Removing provisioned Packages:" -PackageType "AppX" -MountPath $installMountDir -TotalCount $appxPatternsToRemove.Count -StatusColumn $statusColumn
} else {
    Write-Log -msg "Skipped Package Removal"
}

# Remove Capabilities and Windows Packages
if ($DoCapabilitiesRemove) {
    $capabilitiesAndPackagesTotal = $capabilitiesToRemove.Count + $windowsPackagesToRemove.Count
    Remove-Packages -Patterns $capabilitiesToRemove -SectionTitle "Removing Unnecessary Windows Features:" -PackageType "Capability" -MountPath $installMountDir -TotalCount $capabilitiesAndPackagesTotal -StatusColumn $statusColumn
    Remove-Packages -Patterns $windowsPackagesToRemove -SectionTitle "" -PackageType "WindowsPackage" -MountPath $installMountDir -StartIndex ($capabilitiesToRemove.Count + 1) -TotalCount $capabilitiesAndPackagesTotal -StatusColumn $statusColumn
} else {
    Write-Log -msg "Skipped Features Removal"
}
