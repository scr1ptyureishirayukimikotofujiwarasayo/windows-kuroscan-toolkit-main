# menu/02a-menu-modes.ps1 — Safe mode selection. All other modes are CLI-only.
# NOTE: Ultra Micro Mode was fully retired (its implementation, isodebloater-phases\08c-ultra.ps1,
# was dead code -- never dot-sourced by isoDebloater.ps1's phase list). Use Micro Mode instead.
if ($SafeMode) {
    Write-Host "[SAFE MODE] AppX removal only. Safe for any ISO edition." -ForegroundColor Green
    $DoAppxRemove          = $true
    $DoCapabilitiesRemove   = $false
    $DoOnedriveRemove       = $false
    $DoEDGERemove           = $false
    $DoAIRemove             = $false
    $DoTPMBypass            = $false
    $DoUserFoldersEnable    = $false   # Safe mode: AppX removal only, no registry changes
    $DoESDConvert           = $false
    $DoUseOscdimg           = $true
    $DoDefenderRemove       = $false
    $DoWidgetsRemove        = $false
    $DoWinUpdateDisable     = $false
    $DoHyperVRemove         = $false
    $DoExtremeDebloat       = $false
    $DoMicroMode            = $false
    $DoServicesDisable      = $false
    $DoPerformanceTweaks    = $false
    $DoTaskCleanup          = $false
    $DoWinSxSCleanup        = $false
    $DoUseAutounattend      = $false
    $DoOOBEBypass           = $false
    Write-Log -msg "Safe Mode selected"
} elseif (-not $noPrompt) {
    # Interactive mode, no SafeMode: show available options and apply defaults.
    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "  SAFE DEBLOAT" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "  AppX bloatware removal only. Safe for any Windows edition." -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  For other debloat tiers, use CLI parameters:" -ForegroundColor Yellow
    Write-Host "    Aggressive: .\isoDebloater.ps1 -AppxRemove yes -CapabilitiesRemove yes -OnedriveRemove yes -EDGERemove yes -AIRemove yes -WidgetsRemove yes -ServicesDisable yes -PerformanceTweaks yes" -ForegroundColor DarkGray
    Write-Host "    Max strip: .\isoDebloater.ps1 -MicroMode yes" -ForegroundColor DarkGray
    Write-Host "    Full control: .\isoDebloater.ps1 -AppxRemove yes -DefenderRemove no -OOBEBypass yes -EDGERemove no ..." -ForegroundColor DarkGray
    Write-Host ""

    $DoAppxRemove          = Get-ParameterValue -ParameterValue $AppxRemove          -DefaultValue $true  -Question "Remove unnecessary packages?" -Description "Removes bloatware apps"
    $DoCapabilitiesRemove  = Get-ParameterValue -ParameterValue $CapabilitiesRemove   -DefaultValue $false -Question "Remove unnecessary features?" -Description "Removes optional Windows features"
    $DoOnedriveRemove      = Get-ParameterValue -ParameterValue $OnedriveRemove       -DefaultValue $false -Question "Remove OneDrive?" -Description "Completely removes OneDrive"
    $DoEDGERemove          = Get-ParameterValue -ParameterValue $EDGERemove           -DefaultValue $false -Question "Remove Microsoft Edge?" -Description "Removes Edge components"
    $DoAIRemove            = Get-ParameterValue -ParameterValue $AIRemove             -DefaultValue $false -Question "Remove AI Components?" -Description "Removes Copilot, Recall, Paint AI, etc."
    $DoWidgetsRemove       = Get-ParameterValue -ParameterValue $WidgetsRemove        -DefaultValue $false -Question "Remove Widgets completely?" -Description "Disables and removes Widget components"
    $DoServicesDisable     = Get-ParameterValue -ParameterValue $ServicesDisable       -DefaultValue $false -Question "Disable unnecessary services?" -Description "Disables 40+ telemetry/bloat services"
    $DoPerformanceTweaks   = Get-ParameterValue -ParameterValue $PerformanceTweaks     -DefaultValue $false -Question "Apply performance tweaks?" -Description "CPU, memory, network optimizations"
    $DoDefenderRemove      = Get-ParameterValue -ParameterValue $DefenderRemove         -DefaultValue $false -Question "Remove Windows Defender/Security?" -Description "AGGRESSIVE: No antivirus after install"
    $DoTPMBypass           = Get-ParameterValue -ParameterValue $TPMBypass            -DefaultValue $false -Question "Bypass TPM check?" -Description "Only if needed for older hardware"
    $DoUserFoldersEnable   = Get-ParameterValue -ParameterValue $UserFoldersEnable     -DefaultValue $true  -Question "Enable user folders?" -Description "Enables Desktop, Documents, etc."
    $DoESDConvert          = Get-ParameterValue -ParameterValue $ESDConvert           -DefaultValue $false -Question "Compress the ISO? (ESD)" -Description "Reduces ISO file size but takes 15-45min longer"
    $DoUseOscdimg          = Get-ParameterValue -ParameterValue $useOscdimg            -DefaultValue $true  -Question "Use Oscdimg for ISO creation?" -Description "More reliable than IMAPI2FS fallback"
    $DoWinUpdateDisable    = Get-ParameterValue -ParameterValue $WinUpdateDisable      -DefaultValue $false -Question "Disable Windows Update?" -Description "WARNING: May hang Win11 OOBE"
    $DoHyperVRemove        = Get-ParameterValue -ParameterValue $HyperVRemove          -DefaultValue $false -Question "Remove Hyper-V components?" -Description "Removes virtualization platform"
    $DoExtremeDebloat      = Get-ParameterValue -ParameterValue $ExtremeDebloat         -DefaultValue $false -Question "Enable Extreme Debloat?" -Description "Disables more services (MS Account, Bluetooth, Printing)"
    $DoMicroMode           = Get-ParameterValue -ParameterValue $MicroMode             -DefaultValue $false -Question "Enable Micro Debloat mode?" -Description "MAXIMUM stripping: removes WinRE, fonts, all optional features"
    $DoTaskCleanup         = Get-ParameterValue -ParameterValue $TaskCleanup           -DefaultValue $false -Question "Cleanup scheduled tasks?" -Description "CAUTION: Can cause boot hangs"
    $DoWinSxSCleanup       = Get-ParameterValue -ParameterValue $WinSxSCleanup         -DefaultValue $false -Question "Cleanup WinSxS bloat components?" -Description "CAUTION: Conservative removal of bloat WinSxS dirs"
    $DoUseAutounattend     = Get-ParameterValue -ParameterValue $UseAutounattend        -DefaultValue $false -Question "Use Autounattend.xml for unattended setup?" -Description "CAUTION: Modifies OOBE flow"
    $DoOOBEBypass          = Get-ParameterValue -ParameterValue $OOBEBypass            -DefaultValue $false -Question "Automatically bypass OOBE after install?" -Description "Auto-creates admin account, skips OOBE wizard"

    # Show summary
    $onOff = @{ $true = '[ON]'; $false = '[OFF]' }
    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "  YOUR SELECTIONS" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "  $(if($DoAppxRemove){'[ON]'}else{'[OFF]'})  1. Remove AppX packages          $(if($DoCapabilitiesRemove){'[ON]'}else{'[OFF]'})  2. Remove features"
    Write-Host "  $(if($DoOnedriveRemove){'[ON]'}else{'[OFF]'})  3. Remove OneDrive              $(if($DoEDGERemove){'[ON]'}else{'[OFF]'})  4. Remove Edge"
    Write-Host "  $(if($DoAIRemove){'[ON]'}else{'[OFF]'})  5. Remove AI components          $(if($DoTPMBypass){'[ON]'}else{'[OFF]'})  6. Bypass TPM check"
    Write-Host "  $(if($DoUserFoldersEnable){'[ON]'}else{'[OFF]'})  7. Enable user folders          $(if($DoESDConvert){'[ON]'}else{'[OFF]'})  8. Compress to ESD"
    Write-Host "  $(if($DoUseOscdimg){'[ON]'}else{'[OFF]'})  9. Use Oscdimg                  $(if($DoDefenderRemove){'[ON]'}else{'[OFF]'}) 10. Remove Defender"
    Write-Host "  $(if($DoWidgetsRemove){'[ON]'}else{'[OFF]'}) 11. Remove Widgets               $(if($DoWinUpdateDisable){'[ON]'}else{'[OFF]'}) 12. Disable Windows Update"
    Write-Host "  $(if($DoHyperVRemove){'[ON]'}else{'[OFF]'}) 13. Remove Hyper-V               $(if($DoExtremeDebloat){'[ON]'}else{'[OFF]'}) 14. Extreme Debloat"
    Write-Host "  $(if($DoMicroMode){'[ON]'}else{'[OFF]'}) 15. Micro Mode"
    Write-Host "  $(if($DoServicesDisable){'[ON]'}else{'[OFF]'}) 17. Disable services            $(if($DoPerformanceTweaks){'[ON]'}else{'[OFF]'}) 18. Performance tweaks"
    Write-Host "  $(if($DoTaskCleanup){'[ON]'}else{'[OFF]'}) 19. Cleanup tasks                $(if($DoWinSxSCleanup){'[ON]'}else{'[OFF]'}) 20. WinSxS cleanup"
    Write-Host "  $(if($DoUseAutounattend){'[ON]'}else{'[OFF]'}) 21. Autounattend.xml            $(if($DoOOBEBypass){'[ON]'}else{'[OFF]'}) 22. OOBE Bypass"
    Write-Host "========================================" -ForegroundColor Cyan
} else {
    # Unattended mode: apply CLI values or defaults without prompting.
    $DoAppxRemove          = Get-ParameterValue -ParameterValue $AppxRemove          -DefaultValue $true  -Question "Remove unnecessary packages?" -Description "Removes bloatware apps"
    $DoCapabilitiesRemove  = Get-ParameterValue -ParameterValue $CapabilitiesRemove   -DefaultValue $false -Question "Remove unnecessary features?" -Description "Removes optional Windows features"
    $DoOnedriveRemove      = Get-ParameterValue -ParameterValue $OnedriveRemove       -DefaultValue $false -Question "Remove OneDrive?" -Description "Completely removes OneDrive"
    $DoEDGERemove          = Get-ParameterValue -ParameterValue $EDGERemove           -DefaultValue $false -Question "Remove Microsoft Edge?" -Description "Removes Edge components"
    $DoAIRemove            = Get-ParameterValue -ParameterValue $AIRemove             -DefaultValue $false -Question "Remove AI Components?" -Description "Removes Copilot, Recall, Paint AI, etc."
    $DoTPMBypass           = Get-ParameterValue -ParameterValue $TPMBypass            -DefaultValue $false -Question "Bypass TPM check?" -Description "Only if needed for older hardware"
    $DoUserFoldersEnable   = Get-ParameterValue -ParameterValue $UserFoldersEnable     -DefaultValue $true  -Question "Enable user folders?" -Description "Enables Desktop, Documents, etc."
    $DoESDConvert          = Get-ParameterValue -ParameterValue $ESDConvert           -DefaultValue $false -Question "Compress the ISO? (ESD)" -Description "Reduces ISO file size but takes 15-45min longer"
    $DoUseOscdimg          = Get-ParameterValue -ParameterValue $useOscdimg            -DefaultValue $true  -Question "Use Oscdimg for ISO creation?" -Description "More reliable than IMAPI2FS fallback"
    $DoDefenderRemove      = Get-ParameterValue -ParameterValue $DefenderRemove         -DefaultValue $false -Question "Remove Windows Defender/Security?" -Description "AGGRESSIVE: No antivirus after install"
    $DoWidgetsRemove       = Get-ParameterValue -ParameterValue $WidgetsRemove        -DefaultValue $false -Question "Remove Widgets completely?" -Description "Disables and removes Widget components"
    $DoWinUpdateDisable    = Get-ParameterValue -ParameterValue $WinUpdateDisable      -DefaultValue $false -Question "Disable Windows Update?" -Description "WARNING: May hang Win11 OOBE"
    $DoHyperVRemove        = Get-ParameterValue -ParameterValue $HyperVRemove          -DefaultValue $false -Question "Remove Hyper-V components?" -Description "Removes virtualization platform"
    $DoExtremeDebloat      = Get-ParameterValue -ParameterValue $ExtremeDebloat         -DefaultValue $false -Question "Enable Extreme Debloat?" -Description "Disables more services (MS Account, Bluetooth, Printing)"
    $DoMicroMode           = Get-ParameterValue -ParameterValue $MicroMode             -DefaultValue $false -Question "Enable Micro Debloat mode?" -Description "MAXIMUM stripping: removes WinRE, fonts, all optional features"
    $DoServicesDisable     = Get-ParameterValue -ParameterValue $ServicesDisable       -DefaultValue $false -Question "Disable unnecessary services?" -Description "Disables 40+ telemetry/bloat services"
    $DoPerformanceTweaks   = Get-ParameterValue -ParameterValue $PerformanceTweaks     -DefaultValue $false -Question "Apply performance tweaks?" -Description "CPU, memory, network optimizations"
    $DoTaskCleanup         = Get-ParameterValue -ParameterValue $TaskCleanup           -DefaultValue $false -Question "Cleanup scheduled tasks?" -Description "CAUTION: Can cause boot hangs"
    $DoWinSxSCleanup       = Get-ParameterValue -ParameterValue $WinSxSCleanup         -DefaultValue $false -Question "Cleanup WinSxS bloat components?" -Description "CAUTION: Conservative removal of bloat WinSxS dirs"
    $DoUseAutounattend     = Get-ParameterValue -ParameterValue $UseAutounattend        -DefaultValue $false -Question "Use Autounattend.xml for unattended setup?" -Description "CAUTION: Modifies OOBE flow"
    $DoOOBEBypass          = Get-ParameterValue -ParameterValue $OOBEBypass            -DefaultValue $false -Question "Automatically bypass OOBE after install?" -Description "Auto-creates admin account, skips OOBE wizard"
}
