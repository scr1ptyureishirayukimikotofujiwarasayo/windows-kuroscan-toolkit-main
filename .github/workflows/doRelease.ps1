# doRelease.ps1 - Packages the CURRENT, modular toolkit into a release archive.
#
# WHY A ZIP AND NOT A SINGLE isoDebloater.ps1:
# isoDebloater.ps1 is a thin orchestrator that dot-sources modules\Helpers.ps1
# and every file in isodebloater-phases\ (plus its menu\ and tweaks\
# sub-folders) at runtime. It CANNOT run standalone. An earlier version of
# this script generated a fake ~20-line "isoDebloater.ps1" stub that tried to
# download a single monolithic "isoDebloaterScript.ps1" from a URL that no
# longer exists (the project was modularized). That stub was uploaded to
# every GitHub Release, so anyone who downloaded "isoDebloater.ps1" from the
# Releases page (instead of cloning/zipping the repo) got a broken tool.
#
# This script instead stages the real, current toolkit files and folders and
# compresses them into a single self-contained archive that is guaranteed to
# match the repository at the tagged commit.

$ErrorActionPreference = 'Stop'

# $PSScriptRoot = <repo>\.github\workflows when invoked as
# ".\.github\workflows\doRelease.ps1" from the repo root (as the workflow does).
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Write-Host "Repo root: $repoRoot"

$zipName    = "WindowsISOToolkit.zip"
$zipPath    = Join-Path $repoRoot $zipName
$stagingDir = Join-Path ([System.IO.Path]::GetTempPath()) "wit-release-staging"

if (Test-Path $stagingDir) { Remove-Item -LiteralPath $stagingDir -Recurse -Force }
New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

# Everything needed for the toolkit to actually run, staged as-is from the repo.
$includeItems = @(
    "isoDebloater.ps1",
    "modules",
    "isodebloater-phases",
    "rintechtoolkit",
    "BakuretsuClean",
    "tools",
    "docs",
    "autounattend.xml",
    "Cleanup.bat",
    "RunDebloaterSafe.bat",
    "HOWTOUSE.txt",
    "Validate-Scripts.ps1",
    "AGENTS.md",
    "README.md",
    "LICENSE"
)

foreach ($item in $includeItems) {
    $src = Join-Path $repoRoot $item
    if (Test-Path $src) {
        Copy-Item -Path $src -Destination $stagingDir -Recurse -Force
    } else {
        Write-Warning "Release packaging: '$item' not found at '$src' -- skipping"
    }
}

# Strip any work/log artifacts that should never ship in a release
# (defensive -- these shouldn't exist in a clean checkout, but the toolkit
# itself creates them at runtime, so guard against a dirty local test run).
$excludeDirNames = @("logs", "ErrorLogs", "ISOBackup", "ADKDownload")
foreach ($dirName in $excludeDirNames) {
    Get-ChildItem -LiteralPath $stagingDir -Recurse -Directory -Filter $dirName -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}

if (Test-Path $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path (Join-Path $stagingDir '*') -DestinationPath $zipPath -CompressionLevel Optimal

Remove-Item -LiteralPath $stagingDir -Recurse -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $zipPath)) {
    Write-Error "Failed to create release archive at $zipPath"
    exit 1
}

Write-Host "Release archive created: $zipPath ($([math]::Round((Get-Item $zipPath).Length / 1MB, 2)) MB)"
