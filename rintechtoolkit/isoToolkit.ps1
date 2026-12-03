# Windows ISO Customization Toolkit
# Author: shirayukimikoto and fujiwarasayo
# Date: 2026-06-03
# Thin entry point — dot-sources phase files from toolkit-phases\
# Usage: .\isoToolkit.ps1 [-isoPath <path>] [-winEdition <name>] [-outputISO <path>] [-Recipe <recipe.json>]

param([string]$isoPath="", [string]$winEdition="", [string]$outputISO="", [string]$Recipe="")

# Capture the true entry-point path BEFORE dot-sourcing any phase file.
# Inside dot-sourced files $MyInvocation.MyCommand.Path resolves to the
# sourced file, not this file, so admin re-elevation would launch the wrong script.
$script:entryScriptPath = $PSCommandPath

. "$PSScriptRoot\toolkit-phases\00-setup.ps1" -isoPath $isoPath -winEdition $winEdition -outputISO $outputISO -Recipe $Recipe
. "$PSScriptRoot\toolkit-phases\01-helpers.ps1"
. "$PSScriptRoot\toolkit-phases\02a-load-source.ps1"
. "$PSScriptRoot\toolkit-phases\02b-save-build.ps1"
. "$PSScriptRoot\toolkit-phases\03-menu-integrate.ps1"
. "$PSScriptRoot\toolkit-phases\04-menu-remove.ps1"
. "$PSScriptRoot\toolkit-phases\05-menu-customize.ps1"
. "$PSScriptRoot\toolkit-phases\06-menu-tools.ps1"
. "$PSScriptRoot\toolkit-phases\07-main.ps1"
