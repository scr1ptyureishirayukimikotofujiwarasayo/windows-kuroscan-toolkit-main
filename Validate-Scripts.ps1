<#
.SYNOPSIS
    Validates all script files in the Windows ISO Toolkit for syntax errors and optionally auto-fixes them.
.DESCRIPTION
    Uses the PowerShell AST Language.Parser (not just the tokenizer) to detect real syntax errors.
    Can auto-fix common issues: missing closing braces, unterminated double-quoted strings,
    and mojibake/corrupted Unicode in comments.
.PARAMETER Fix
    Attempt to auto-fix detected syntax errors and write the corrected file back to disk.
.PARAMETER Verbose
    Show line counts and file sizes for files that pass validation.
#>

param(
    [switch]$Fix,
    [switch]$Verbose
)

$scriptRoot = $PSScriptRoot
$totalErrors   = 0
$totalWarnings = 0
$totalPassed   = 0
$totalFixed    = 0

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Windows ISO Toolkit - Script Validator" -ForegroundColor Cyan
if ($Fix) {
    Write-Host "  MODE: Validate + Auto-Fix"             -ForegroundColor Yellow
} else {
    Write-Host "  MODE: Validate only  (use -Fix to auto-fix)" -ForegroundColor DarkGray
}
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# ---------------------------------------------------------------------------
# File list
# ---------------------------------------------------------------------------
$files = @(
    # Main orchestrator
    "$scriptRoot\isoDebloater.ps1",
    # Modules (thin loader + split helper files)
    "$scriptRoot\modules\Helpers.ps1",
    "$scriptRoot\modules\helpers\Helpers-logging.ps1",
    "$scriptRoot\modules\helpers\Helpers-filesystem.ps1",
    "$scriptRoot\modules\helpers\Helpers-ui.ps1",
    "$scriptRoot\modules\helpers\Helpers-dism.ps1",
    "$scriptRoot\modules\helpers\Helpers-cache.ps1",
    "$scriptRoot\modules\helpers\Helpers-image.ps1",
    # Debloater phases
    "$scriptRoot\isodebloater-phases\00-init.ps1",
    "$scriptRoot\isodebloater-phases\01a-mount-prep.ps1",
    "$scriptRoot\isodebloater-phases\01b-mount-wim.ps1",
    "$scriptRoot\isodebloater-phases\01c-detect.ps1",
    "$scriptRoot\isodebloater-phases\02a-menu.ps1",
    "$scriptRoot\isodebloater-phases\menu\02a-menu-modes.ps1",
    "$scriptRoot\isodebloater-phases\menu\02a-menu-confirmations.ps1",
    "$scriptRoot\isodebloater-phases\03-packages.ps1",
    "$scriptRoot\isodebloater-phases\04a-onedrive-edge.ps1",
    "$scriptRoot\isodebloater-phases\04b-ai-reg.ps1",
    "$scriptRoot\isodebloater-phases\05-tweaks.ps1",
    "$scriptRoot\isodebloater-phases\tweaks\05a-tweaks-core.ps1",
    "$scriptRoot\isodebloater-phases\tweaks\05b-tweaks-tasks.ps1",
    "$scriptRoot\isodebloater-phases\06-services.ps1",
    "$scriptRoot\isodebloater-phases\07a-defender.ps1",
    "$scriptRoot\isodebloater-phases\07b-tasks.ps1",
    "$scriptRoot\isodebloater-phases\07c-winsxs.ps1",
    "$scriptRoot\isodebloater-phases\07d-privacy.ps1",
    "$scriptRoot\isodebloater-phases\08a-micro.ps1",
    "$scriptRoot\isodebloater-phases\08b-oobe.ps1",
    "$scriptRoot\isodebloater-phases\08d-unload-cleanup.ps1",
    "$scriptRoot\isodebloater-phases\09a-health.ps1",
    "$scriptRoot\isodebloater-phases\09b-export.ps1",
    "$scriptRoot\isodebloater-phases\09c-build.ps1",
    "$scriptRoot\isodebloater-phases\09d-verify.ps1",
    # Toolkit
    "$scriptRoot\rintechtoolkit\isoToolkit.ps1",
    # Toolkit phases
    "$scriptRoot\rintechtoolkit\toolkit-phases\00-setup.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\01-helpers.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\02a-load-source.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\02b-save-build.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\03-menu-integrate.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\04-menu-remove.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\05-menu-customize.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\06-menu-tools.ps1",
    "$scriptRoot\rintechtoolkit\toolkit-phases\07-main.ps1",
    # Toolkit customize/tools sub-phases (discovered dynamically below)
    # BakuretsuClean (single standalone script, no dot-sourced phases)
    "$scriptRoot\BakuretsuClean\WindowsUltraDebloater.ps1",
    # GitHub
    "$scriptRoot\.github\workflows\doRelease.ps1"
)

# Dynamically add toolkit tools/ and customize/ sub-phases
foreach ($subDir in @("$scriptRoot\rintechtoolkit\toolkit-phases\tools", "$scriptRoot\rintechtoolkit\toolkit-phases\customize")) {
    if (Test-Path $subDir) {
        $files += @(Get-ChildItem -LiteralPath $subDir -Filter "*.ps1" | Select-Object -ExpandProperty FullName)
    }
}

# ---------------------------------------------------------------------------
# Orphan detection
# ---------------------------------------------------------------------------
# Catches ".ps1" files that exist under a phases/ directory but are not
# dot-sourced by any known entry point in this file's $files list above.
# This class of bug has bitten this repo before: files like
# isodebloater-phases\08c-ultra.ps1, 02-prompts.ps1, 02b-presets.ps1,
# 02c-manual-cascades.ps1, 01-mount.ps1, 04-features.ps1, 08-modes.ps1, and
# 09-finalize.ps1 were leftover pre-split/pre-refactor duplicates that sat in
# the "live" phases folder, still passed syntax validation, and were still
# documented as active in AGENTS.md/docs/MAINTENANCE.md -- despite never
# actually running. Keep this list in sync with isoDebloater.ps1's
# $phaseList (and the sub dot-source chains in 02a-menu.ps1 / 05-tweaks.ps1)
# whenever phase files are added, split, removed, or renamed.
$phaseDirsToScan = @(
    "$scriptRoot\isodebloater-phases",
    "$scriptRoot\rintechtoolkit\toolkit-phases"
)
$knownFullPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($f in $files) {
    $resolved = Resolve-Path -LiteralPath $f -ErrorAction SilentlyContinue
    if ($resolved) { [void]$knownFullPaths.Add($resolved.Path) }
}

$orphans = @()
foreach ($dir in $phaseDirsToScan) {
    if (-not (Test-Path $dir)) { continue }
    Get-ChildItem -LiteralPath $dir -Recurse -Filter "*.ps1" | ForEach-Object {
        if (-not $knownFullPaths.Contains($_.FullName)) { $orphans += $_.FullName }
    }
}

if ($orphans.Count -gt 0) {
    Write-Host ""
    Write-Host "========================================" -ForegroundColor Red
    Write-Host "  ORPHANED PHASE FILE(S) DETECTED" -ForegroundColor Red
    Write-Host "========================================" -ForegroundColor Red
    Write-Host "  These .ps1 files exist under a phases/ directory but are NOT" -ForegroundColor Yellow
    Write-Host "  dot-sourced by any known entry point and are NOT in this" -ForegroundColor Yellow
    Write-Host "  validator's file list. They are almost certainly dead code" -ForegroundColor Yellow
    Write-Host "  left over from a refactor -- wire them in, or delete them:" -ForegroundColor Yellow
    foreach ($o in $orphans) { Write-Host "    - $o" -ForegroundColor Red }
    Write-Host ""
    $totalErrors += $orphans.Count
}

# ---------------------------------------------------------------------------
# Helper: parse a file with the full AST parser, return list of parse errors
# ---------------------------------------------------------------------------
function Get-ParseErrors {
    param([string]$FilePath)
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile(
        $FilePath, [ref]$null, [ref]$parseErrors
    )
    return $parseErrors
}

# ---------------------------------------------------------------------------
# Helper: parse a string with the full AST parser, return list of parse errors
# ---------------------------------------------------------------------------
function Get-ParseErrorsFromString {
    param([string]$Content)
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput(
        $Content, [ref]$null, [ref]$parseErrors
    )
    return $parseErrors
}

# ---------------------------------------------------------------------------
# Auto-fix engine
# Returns [string] fixed content, or $null if it could not fix.
# ---------------------------------------------------------------------------
function Invoke-AutoFix {
    param(
        [string]$FilePath,
        [System.Management.Automation.Language.ParseError[]]$ParseErrors
    )

    $content = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    $changed = $false

    # --- Fix 1: Mojibake / corrupted Unicode sequences in comments ---
    # These arise when UTF-8 multi-byte sequences are misread as Win-1252.
    # We target the specific garbled byte patterns seen in this repo's files.
    # All patterns are expressed as .NET char-code ranges to avoid any
    # encoding issues in the script source itself.

    # Unicode replacement character U+FFFD
    $uFFFD = [char]0xFFFD
    # Common mojibake prefix: U+00E2 U+20AC followed by a punctuation char
    $uE2   = [char]0x00E2
    $u20AC = [char]0x20AC

    # Remove U+FFFD replacement characters that appear in comments
    if ($content.Contains($uFFFD)) {
        $content = $content.Replace([string]$uFFFD, '')
        $changed = $true
    }

    # Replace â€" / â€" style mojibake (U+00E2 U+20AC + punctuation) with a dash
    $mojibakePrefix = [string]$uE2 + [string]$u20AC
    if ($content.Contains($mojibakePrefix)) {
        # Replace the 3-char mojibake sequence (prefix + any char) with a hyphen
        $content = [regex]::Replace($content, [regex]::Escape($mojibakePrefix) + '.', '-')
        $changed = $true
    }

    # Remove stray high-codepoint junk sequences (U+00C2 U+00A0 and similar
    # non-breaking space corruptions that appear as "Â " in the output)
    $uC2 = [char]0x00C2
    $uA0 = [char]0x00A0
    $nbspMojibake = [string]$uC2 + [string]$uA0
    if ($content.Contains($nbspMojibake)) {
        $content = $content.Replace($nbspMojibake, ' ')
        $changed = $true
    }

    # Re-parse after encoding fixes — subsequent structural fixes depend on clean text
    $currentErrors = Get-ParseErrorsFromString -Content $content

    # --- Fix 2: Unterminated double-quoted string ---
    # The parser reports "The string is missing the terminator: `"" 
    foreach ($err in $currentErrors) {
        if ($err.Message -like '*missing the terminator*"*') {
            $lineIndex = $err.Extent.StartLineNumber - 1   # 0-based
            $lines = $content -split "`n"
            if ($lineIndex -lt $lines.Count) {
                $line = $lines[$lineIndex]
                # Count unescaped double-quotes on the line; if odd, append closing quote
                $quoteCount = ($line.ToCharArray() | Where-Object { $_ -eq '"' }).Count
                if ($quoteCount % 2 -ne 0) {
                    $lines[$lineIndex] = $line.TrimEnd() + '"'
                    $content = $lines -join "`n"
                    $changed = $true
                }
            }
        }
    }

    # Re-parse after string fixes
    $currentErrors = Get-ParseErrorsFromString -Content $content

    # --- Fix 3: Missing closing brace(s) ---
    # Count structural brace depth ignoring braces inside strings/comments.
    # Strategy: ask the AST parser how many "Missing closing '}'" errors it sees,
    # which tells us the net depth. Append that many closing braces at the end.
    $missingClose = @($currentErrors | Where-Object { $_.Message -like "*Missing closing '}'*" })
    if ($missingClose.Count -gt 0) {
        # Use a simple depth counter that skips string literals
        $depth   = 0
        $inDStr  = $false   # inside "..."
        $inSStr  = $false   # inside '...'
        $inComment = $false # inside #...
        $chars   = $content.ToCharArray()
        for ($i = 0; $i -lt $chars.Length; $i++) {
            $c = $chars[$i]
            $prev = if ($i -gt 0) { $chars[$i-1] } else { [char]0 }
            # Handle line comments
            if ($c -eq '#' -and -not $inDStr -and -not $inSStr) { $inComment = $true }
            if ($c -eq "`n") { $inComment = $false }
            if ($inComment) { continue }
            # Handle double-quoted strings (naive, ignores escape sequences)
            if ($c -eq '"' -and -not $inSStr) { $inDStr = -not $inDStr; continue }
            if ($inDStr) { continue }
            # Handle single-quoted strings
            if ($c -eq "'" -and -not $inDStr) { $inSStr = -not $inSStr; continue }
            if ($inSStr) { continue }
            # Count braces
            if ($c -eq '{') { $depth++ }
            elseif ($c -eq '}') { $depth-- }
        }
        if ($depth -gt 0) {
            $content = $content.TrimEnd()
            $content += ("`n}" * $depth)
            $changed = $true
        }
    }

    # --- Fix 4: Unexpected extra closing brace ---
    $unexpectedClose = @($currentErrors | Where-Object { $_.Message -like "*Unexpected token '}'*" })
    if ($unexpectedClose.Count -gt 0) {
        # Same depth logic — if depth < 0 we have surplus braces
        $depth   = 0
        $inDStr  = $false
        $inSStr  = $false
        $inComment = $false
        $chars   = $content.ToCharArray()
        for ($i = 0; $i -lt $chars.Length; $i++) {
            $c = $chars[$i]
            if ($c -eq '#' -and -not $inDStr -and -not $inSStr) { $inComment = $true }
            if ($c -eq "`n") { $inComment = $false }
            if ($inComment) { continue }
            if ($c -eq '"' -and -not $inSStr) { $inDStr = -not $inDStr; continue }
            if ($inDStr) { continue }
            if ($c -eq "'" -and -not $inDStr) { $inSStr = -not $inSStr; continue }
            if ($inSStr) { continue }
            if ($c -eq '{') { $depth++ }
            elseif ($c -eq '}') { $depth-- }
        }
        if ($depth -lt 0) {
            # Remove surplus closing braces from the end of the file
            $surplus = [Math]::Abs($depth)
            $lines = $content -split "`n"
            for ($r = $lines.Count - 1; $r -ge 0 -and $surplus -gt 0; $r--) {
                $stripped = $lines[$r].Trim()
                if ($stripped -eq '}') {
                    $lines[$r] = $lines[$r] -replace '^\s*\}', ''
                    $surplus--
                    $changed = $true
                }
            }
            if ($changed) {
                $content = $lines -join "`n"
            }
        }
    }

    if ($changed) { return $content } else { return $null }
}

# ---------------------------------------------------------------------------
# Main validation loop
# ---------------------------------------------------------------------------
$processedFiles = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

foreach ($file in $files) {
    # Deduplicate (tools discovery may overlap explicit list)
    if (-not $processedFiles.Add($file)) { continue }

    if (-not (Test-Path -LiteralPath $file)) {
        $fileName    = Split-Path $file -Leaf
        Write-Host "  [MISSING] $fileName (expected file not found)" -ForegroundColor Red
        $totalErrors++
        continue
    }

    $fileName    = Split-Path $file -Leaf
    $parent      = Split-Path (Split-Path $file -Parent) -Leaf
    $grandparent = Split-Path (Split-Path (Split-Path $file -Parent) -Parent) -Leaf
    $displayName = switch -Regex ($file) {
        'toolkit-phases\\tools' { "tools\$fileName"; break }
        'phases'                { "$parent\$fileName"; break }
        default                 { $fileName }
    }

    Write-Host "  [CHECK] $displayName" -NoNewline

    $parseErrors = Get-ParseErrors -FilePath $file

    if ($parseErrors.Count -eq 0) {
        Write-Host " [PASS]" -ForegroundColor Green
        $totalPassed++

        if ($Verbose) {
            $lineCount = (Get-Content -LiteralPath $file | Measure-Object -Line).Lines
            $sizeKB    = [math]::Round((Get-Item -LiteralPath $file).Length / 1KB, 1)
            Write-Host "         $lineCount lines, $sizeKB KB" -ForegroundColor DarkGray
        }
        continue
    }

    # --- Errors found ---
    Write-Host " [FAIL]" -ForegroundColor Red
    foreach ($e in $parseErrors) {
        $lineNum = $e.Extent.StartLineNumber
        Write-Host ("         Line {0,4}: {1}" -f $lineNum, $e.Message) -ForegroundColor Red
    }

    if ($Fix) {
        $fixedContent = Invoke-AutoFix -FilePath $file -ParseErrors $parseErrors

        if ($null -ne $fixedContent) {
            # Verify the fix actually resolved the errors
            $remainingErrors = Get-ParseErrorsFromString -Content $fixedContent

            if ($remainingErrors.Count -eq 0) {
                [System.IO.File]::WriteAllText($file, $fixedContent, [System.Text.Encoding]::UTF8)
                Write-Host "         [FIXED] All $($parseErrors.Count) error(s) resolved. File updated." -ForegroundColor Green
                $totalFixed++
                $totalPassed++
            } elseif ($remainingErrors.Count -lt $parseErrors.Count) {
                [System.IO.File]::WriteAllText($file, $fixedContent, [System.Text.Encoding]::UTF8)
                Write-Host ("         [PARTIAL FIX] {0} of {1} error(s) fixed. File updated. Remaining:" -f `
                    ($parseErrors.Count - $remainingErrors.Count), $parseErrors.Count) -ForegroundColor Yellow
                foreach ($re in $remainingErrors) {
                    Write-Host ("           Line {0,4}: {1}" -f $re.Extent.StartLineNumber, $re.Message) -ForegroundColor Yellow
                }
                $totalFixed++
                $totalErrors++
            } else {
                Write-Host "         [NO FIX] Auto-fix made no improvement. Manual review required." -ForegroundColor Yellow
                $totalErrors++
            }
        } else {
            Write-Host "         [NO FIX] No automatic fix available. Manual review required." -ForegroundColor Yellow
            $totalErrors++
        }
    } else {
        $totalErrors++
    }
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "========================================"
if ($Fix) {
    Write-Host ("  RESULTS: {0} passed, {1} fixed, {2} skipped, {3} still have errors" -f `
        $totalPassed, $totalFixed, $totalWarnings, $totalErrors)
} else {
    Write-Host ("  RESULTS: {0} passed, {1} skipped, {2} errors" -f `
        $totalPassed, $totalWarnings, $totalErrors)
    if ($totalErrors -gt 0) {
        Write-Host "  TIP: Run with -Fix to attempt automatic repair" -ForegroundColor DarkGray
    }
}

if ($totalErrors -gt 0) {
    Write-Host "  FIX REQUIRED: $totalErrors issue(s) found (syntax errors and/or missing/orphaned phase files)" -ForegroundColor Red
} elseif ($totalWarnings -gt 0) {
    Write-Host "  OK ($totalWarnings file(s) missing, no syntax errors in found files)" -ForegroundColor Yellow
} else {
    Write-Host "  ALL CLEAN" -ForegroundColor Green
}
Write-Host "========================================"

exit $totalErrors
