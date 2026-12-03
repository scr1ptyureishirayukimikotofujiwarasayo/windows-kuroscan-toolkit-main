# Helpers-logging.ps1 — Logging functions and global cache variables

# ============================================================
# GLOBAL PACKAGE CACHE -- populated once in phase 6, reused by phases 10 & 11
# Avoids repeated 60-second DISM lock-wait hangs after heavy package removal
# ============================================================
$script:cachedAppxPackages  = $null   # [object[]] result of Get-ProvisionedAppxPackage
$script:cachedAppxMountPath = $null   # which mountdir the cache is for

# Logging infrastructure - variables are set by caller (isoDebloater.ps1)
# Expected variables from caller scope:
#   $script:scriptDirectory, $script:logFilePath, $script:errorLogDir, $script:runTimestamp
#   $script:errorLogPath, $script:errorSummaryPath
#   $script:ErrorCount, $script:WarnCount, $script:ErrorItems, $script:WarnItems, $script:SkipItems
#   $script:transcript

# Function to write logs
function Write-Log {
    [CmdletBinding()]
    param ([Parameter(ValueFromPipeline=$true)][object]$InputObj, [string]$msg, [switch]$Raw, [string]$Sep = " || ")
    process {
        $content = if ($msg) { $msg } elseif ($null -ne $InputObj) { if ($InputObj -is [string]) { $InputObj } else { $InputObj | Out-String } } else { return }
        if (-not $Raw -and ($content = $content.Trim())) {
            $lines = @($content -split '\n' | Where-Object { $_.Trim() })
            $cut = $lines | Where-Object { $_ -match '^\s*\+\s*(CategoryInfo|FullyQualifiedErrorId)\s*:' } | Select-Object -First 1
            if ($cut) { $lines = $lines[0..($lines.IndexOf($cut) - 1)] }
            if ($lines.Count -gt 1) {
                $processedLines = foreach ($line in $lines) {
                    $trimmed = $line.Trim()
                    if ($trimmed -match '^At\s+(.+)') { "At $($matches[1])" }
                    elseif ($trimmed -match '^\s*\+\s*~+') { continue }
                    elseif ($trimmed -match '^\s*\+\s*(.+)') { "+ " + ($matches[1] -replace '\s{2,}', ' ') }
                    elseif ($trimmed -match '^\s*\+?\s*(\w+\w+)\s*:\s*(.+)') { "$($matches[1]): $($matches[2])" }
                    elseif ($trimmed -notmatch '^-{4,}' -and $trimmed) { $trimmed -replace '\s{2,}', ' ' }
                }
                $content = $processedLines -join $Sep
            } else { $content = $content -replace '\s{2,}', ' ' }
        }
        if ($content) { Add-Content -Path "$logFilePath" -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $content" }
    }
}

# Function to write errors to dedicated error log
function Write-ErrorLog {
    param(
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet("ERROR","WARN","SKIP","INFO")][string]$Level = "ERROR",
        [string]$Source = ""
    )
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $sourceStr = if ($Source) { "[$Source] " } else { "" }
    $line = "$timestamp [$Level] ${sourceStr}$Message"
    Add-Content -Path $errorLogPath -Value $line -ErrorAction SilentlyContinue
    switch ($Level) {
        "ERROR"  { $script:ErrorCount++; [void]$script:ErrorItems.Add($line) }
        "WARN"   { $script:WarnCount++;  [void]$script:WarnItems.Add($line) }
        "SKIP"   { [void]$script:SkipItems.Add($line) }
    }
}

# Function to write error summary at end of script
function Write-ErrorSummary {
    $summary = @"
================================================================
ERROR LOG SUMMARY
================================================================
Run: $runTimestamp
Errors:   $($script:ErrorCount)
Warnings: $($script:WarnCount)
Skips:    $($script:SkipItems.Count)

"@
    if ($script:ErrorItems.Count -gt 0) {
        $summary += "`n--- ERRORS ($($script:ErrorItems.Count)) ---`n"
        $summary += ($script:ErrorItems -join "`n") + "`n"
    }
    if ($script:WarnItems.Count -gt 0) {
        $summary += "`n--- WARNINGS ($($script:WarnItems.Count)) ---`n"
        $summary += ($script:WarnItems -join "`n") + "`n"
    }
    if ($script:SkipItems.Count -gt 0) {
        $summary += "`n--- SKIPPED ($($script:SkipItems.Count)) ---`n"
        $summary += ($script:SkipItems -join "`n") + "`n"
    }
    $summary += "`n================================================================`nFull error log: $errorLogPath`nScript log: $logFilePath`n================================================================`n"
    Add-Content -Path $errorSummaryPath -Value $summary -ErrorAction SilentlyContinue
    Write-Log -msg "Error summary written to $errorSummaryPath"
    Write-Log -msg "Run stats: $($script:ErrorCount) errors, $($script:WarnCount) warnings, $($script:SkipItems.Count) skips"
    Add-Content -Path $logFilePath -Value "`n$summary"
}
