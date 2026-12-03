# ============================================================
# ISO HEALTH CHECK
# Runs dism /CheckHealth on the mounted image.
# If issues found, reports them and asks user whether to proceed.
# Full repair (RestoreHealth from backup ISO) was removed due to
# complexity and fragility — use the rintechtoolkit for repairs.
# ============================================================
Write-Host ("`n[INFO] Running ISO health check...") -ForegroundColor Cyan
Write-Log -msg "Health check: scanning component store"

$healthResult = & dism /Image:"$installMountDir" /Cleanup-Image /CheckHealth /English 2>&1 | Out-String
Write-Log -msg "Health check output: $($healthResult.Trim() -replace '\s+',' ')"

if ($healthResult -match 'healthy|No component') {
    Write-Host "  [OK] Component store is healthy" -ForegroundColor Green
    Write-Log -msg "Health check: component store is healthy"
} else {
    Write-Host "  [WARN] Component store may have issues." -ForegroundColor Yellow
    Write-Host "  For repairs, use the rintechtoolkit ISO repair tool." -ForegroundColor Yellow
    Write-Log -msg "Health check: potential issues detected"
    Write-ErrorLog -Message "Component store may have issues: $($healthResult.Trim() -replace '\s+',' ')" -Level "WARN" -Source "Health"
}

# Check critical files exist
$criticalFiles = @(
    "$installMountDir\Windows\explorer.exe",
    "$installMountDir\Windows\System32\config\SOFTWARE",
    "$installMountDir\Windows\System32\config\SYSTEM",
    "$installMountDir\Windows\System32\config\SAM",
    "$installMountDir\Windows\System32\config\SECURITY",
    "$installMountDir\Windows\System32\config\DEFAULT",
    "$installMountDir\Windows\System32\cmd.exe",
    "$installMountDir\Windows\System32\winlogon.exe",
    "$installMountDir\Windows\System32\winload.exe",
    "$installMountDir\Windows\System32\winload.efi",
    "$installMountDir\Windows\System32\ntoskrnl.exe",
    "$installMountDir\Windows\System32\smss.exe"
)
$missingCritical = @($criticalFiles | Where-Object { -not (Test-Path $_) })
if ($missingCritical.Count -gt 0) {
    Write-Host "  [FATAL] Critical files missing:" -ForegroundColor Red
    $missingCritical | ForEach-Object { Write-Host "    - $_" -ForegroundColor Red }
    Write-Log -msg "Health check: critical files missing: $($missingCritical -join ', ')"
    Write-ErrorLog -Message "Critical system files missing: $($missingCritical -join ', ')" -Level "ERROR" -Source "Health"
    throw "Critical files missing from mounted image"
} else {
    Write-Host "  [OK] All critical system files present" -ForegroundColor Green
    Write-Log -msg "Health check: all critical files verified"
}
