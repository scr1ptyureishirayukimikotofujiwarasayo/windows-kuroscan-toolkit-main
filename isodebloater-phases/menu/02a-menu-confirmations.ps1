# menu/02a-menu-confirmations.ps1 — TPM bypass prompt, ESD prompt, LTSC guidance

# ============================================================
# MICRO MODE CASCADE
# ============================================================
if ($DoMicroMode) {
    Write-Host "`n[MICRO MODE] MAXIMUM stripping enabled." -ForegroundColor Magenta
    Write-Log -msg "Micro Mode enabled - cascading aggressive options"
    $DoAppxRemove            = $true
    $DoCapabilitiesRemove     = $true
    $DoOnedriveRemove         = $true
    $DoEDGERemove             = $true
    $DoAIRemove               = $true
    $DoDefenderRemove         = $true
    $DoWidgetsRemove          = $true
    $DoWinUpdateDisable       = $true
    $DoHyperVRemove           = $true
    $DoExtremeDebloat         = $true
    $DoServicesDisable        = $true
    $DoPerformanceTweaks      = $true
    $DoTaskCleanup            = $true
    $DoWinSxSCleanup          = $true
    $DoUserFoldersEnable      = $true
    $DoOOBEBypass             = $true
}

# ============================================================
# LTSC PROTECTION
# ============================================================
if ($isLTSC) {
    if ($DoMicroMode) {
        Write-Host "`n[LTSC GUARD] Servicing stack protected." -ForegroundColor Cyan
        Write-Log -msg "LTSC guard: protecting servicing stack"
        $DoWinSxSCleanup = $false
    }
}

# ============================================================
# TPM BYPASS -- always asked regardless of mode
# ============================================================
if (-not $noPrompt) {
     Write-Host "`n========================================" -ForegroundColor Cyan
     Write-Host "  TPM / HARDWARE REQUIREMENT BYPASS" -ForegroundColor Cyan
     Write-Host "========================================" -ForegroundColor Cyan
     Write-Host "  Allows Windows 11 install on unsupported hardware." -ForegroundColor DarkGray
     Write-Host "  Modifies boot.wim. A backup is made automatically." -ForegroundColor Yellow
     Write-Host ""
     $DoTPMBypass = Get-ParameterValue -ParameterValue $TPMBypass -DefaultValue $DoTPMBypass -Question "Bypass TPM and hardware checks?" -Description "Modifies boot.wim to skip TPM/CPU/RAM checks"
}

# ============================================================
# ESD COMPRESSION -- always asked regardless of mode
# ============================================================
if (-not $noPrompt) {
     $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $DoESDConvert -Question "Compress the ISO? (ESD compression)" -Description "Reduces ISO size ~30% but takes 15-45min longer"
}
