# AGENTS.md - AI Assistant Instructions for Windows ISO Toolkit

This document tells AI coding assistants how to work on this project.

## Project Overview

Windows ISO Toolkit (All-in-One) - Three integrated PowerShell tools for creating stripped/customized Windows ISOs:

1. **isoDebloater.ps1** - Main ISO debloater (strips bloat from Windows ISOs)
2. **rintechtoolkit/isoToolkit.ps1** - ISO modding/repair toolkit
3. **BakuretsuClean/WindowsUltraDebloater.ps1** - Live OS debloater

## Critical Rules

### 1. NONE of these files can be syntax checked or executed on the current machine
- The scripts require Windows ADK, DISM, mounted ISOs, and admin privileges
- PowerShell parsing (`Get-Command`, `Invoke-Expression`, etc.) can be tried but may fail due to missing dependencies
- `Validate-Scripts.ps1` is the official syntax checker - run it after changes

### 2. Context Management
- The debloater script was split into modules because context limits cause AI degradation
- When fixing a specific feature (e.g. Edge removal), ONLY read the relevant `isodebloater-phases\*.ps1` file (see file map below) - don't load the whole project
- When fixing config (e.g. adding a package to remove), ONLY read `isodebloater-phases\03-packages.ps1` - it's the single source of truth for removal lists
- When fixing a helper function, ONLY read the relevant `modules\helpers\Helpers-*.ps1` file
- Only read `isoDebloater.ps1` if you need to understand the flow/orchestration
- **Do not create files that duplicate an existing phase's logic "for safety" or "as a backup".** This repo previously accumulated ~9,000 lines of exactly that kind of dead code (see the note under the file map) because pre-split/pre-refactor versions of phase files were never deleted. If you split a file, delete the original in the same change and update `Validate-Scripts.ps1`'s file list.

### 3. Module File Map

| File | Size | Content | Read When |
|------|------|---------|-----------|
| `isoDebloater.ps1` | ~260 lines | Orchestrator: param block, phase loop, checkpoint/resume, crash trap. Dot-sources phase files from `isodebloater-phases/`. | Understanding flow, checkpoint issues |
| `modules\Helpers.ps1` | 10 lines | Thin loader -- dot-sources `modules\helpers\*.ps1` in order (logging, filesystem, ui, dism, cache, image) | Load order issues |
| `modules\helpers\Helpers-logging.ps1` | ~90 lines | `Write-Log`, `Write-ErrorLog`, `Write-ErrorSummary` | No logs appearing, missing error details |
| `modules\helpers\Helpers-filesystem.ps1` | ~160 lines | `Set-Ownership`, `Set-OwnAndRemove`, `Remove-FilesParallel` | Access denied errors |
| `modules\helpers\Helpers-ui.ps1` | ~100 lines | `Get-Confirmation`, `Get-ParameterValue`, `Remove-TempFiles`, skip watcher | Prompt/parameter/skip issues |
| `modules\helpers\Helpers-dism.ps1` | ~225 lines | `Invoke-DismFailsafe`, `Clear-MountPoint`, `Invoke-DismWithTimeout`, `Invoke-DismRetryGet` | DISM errors, hangs, mount cleanup |
| `modules\helpers\Helpers-cache.ps1` | ~50 lines | `Wait-ForDismIdle`, `Get-CachedAppxPackages` | Repeated DISM queries, cache issues |
| `modules\helpers\Helpers-image.ps1` | ~110 lines | `Test-InternetConnection`, `Get-WimDetails`, `Get-ImageIndex` | Version/language detection, oscdimg download |
| `isodebloater-phases\00-init.ps1` | ~80 lines | Initialization: dot-sources Helpers, sets up logging, ISO picker | Startup flow, ISO selection issues |
| `isodebloater-phases\01a-mount-prep.ps1` | ~120 lines | ISO backup, mount, robocopy extraction | Mount/copy failures |
| `isodebloater-phases\01b-mount-wim.ps1` | ~250 lines | WIM/ESD detection, mount, verification, stale mount cleanup | WIM mount failures |
| `isodebloater-phases\01c-detect.ps1` | ~80 lines | Build number, language, LTSC detection | Detection/language issues |
| `isodebloater-phases\02a-menu.ps1` | 4 lines | Thin orchestrator -- dot-sources `menu\02a-menu-modes.ps1` and `menu\02a-menu-confirmations.ps1` | Menu flow |
| `isodebloater-phases\menu\02a-menu-modes.ps1` | ~100 lines | Safe Mode gate + interactive/CLI prompts for all debloat options | Prompt text, defaults, CLI param wiring |
| `isodebloater-phases\menu\02a-menu-confirmations.ps1` | ~55 lines | Micro Mode cascade, LTSC guard, TPM/ESD prompts | Cascade logic, LTSC protection |
| `isodebloater-phases\03-packages.ps1` | ~330 lines | Package lists + Remove-Packages function for AppX/Capability/WindowsPackage | Adding/removing packages from debloat tiers |
| `isodebloater-phases\04a-onedrive-edge.ps1` | ~210 lines | OneDrive & Edge removal, ownership escalation | OneDrive/Edge removal issues |
| `isodebloater-phases\04b-ai-reg.ps1` | ~180 lines | AI/Copilot removal + registry hive loading (zCOMPONENTS, zDEFAULT, zNTUSER, zSOFTWARE, zSYSTEM) | AI removal, registry loading issues |
| `isodebloater-phases\05-tweaks.ps1` | 4 lines | Thin orchestrator -- dot-sources `tweaks\05a-tweaks-core.ps1` and `tweaks\05b-tweaks-tasks.ps1` | Registry tweak issues |
| `isodebloater-phases\tweaks\05a-tweaks-core.ps1` | ~230 lines | Sponsored apps, telemetry, ads, BitLocker, OneDrive, GameDVR, OOBE, autounattend, TPM bypass, user folders | Registry tweak issues |
| `isodebloater-phases\tweaks\05b-tweaks-tasks.ps1` | ~100 lines | Task GUID cleanup | Scheduled task issues |
| `isodebloater-phases\06-services.ps1` | ~250 lines | Service disabling, performance tweaks, Widgets, Hyper-V, Windows Update disable | Service/tweak behavior |
| `isodebloater-phases\07a-defender.ps1` | ~170 lines | Aggressive Defender removal: services, policies, tasks, files, WinSxS, RunOnce | Defender removal issues |
| `isodebloater-phases\07b-tasks.ps1` | ~80 lines | Additional scheduled task cleanup | Scheduled task issues |
| `isodebloater-phases\07c-winsxs.ps1` | ~130 lines | Conservative WinSxS bloat cleanup | WinSxS issues |
| `isodebloater-phases\07d-privacy.ps1` | ~70 lines | Privacy tweaks: activity, location, Cortana, telemetry, sync | Privacy issues |
| `isodebloater-phases\08a-micro.ps1` | ~190 lines | Micro Mode: WinRE, WU strip, fonts, deep WinSxS, aggressive registry | Micro mode issues |
| `isodebloater-phases\08b-oobe.ps1` | ~80 lines | SetupComplete.cmd injection + offline OOBE bypass keys | OOBE bypass issues |
| `isodebloater-phases\08d-unload-cleanup.ps1` | ~70 lines | Registry unload + DISM component cleanup | Registry unload issues |
| `isodebloater-phases\09a-health.ps1` | ~250 lines | Health check: component store scan, 4-pass repair, file verification, registry hive validation | Health check/repair issues |
| `isodebloater-phases\09b-export.ps1` | ~170 lines | WIM export (ESD/WIM compression), validation, replacement | Export/compression issues |
| `isodebloater-phases\09c-build.ps1` | ~260 lines | ISO build (oscdimg download, oscdimg/IMAPI2FS bootable ISO) | ISO build issues |
| `isodebloater-phases\09d-verify.ps1` | ~70 lines | Final ISO verification + cleanup + error summary | Verification issues |
| `rintechtoolkit\isoToolkit.ps1` | 22 lines | Thin entry point — dot-sources toolkit-phases/ | Toolkit flow |
| `BakuretsuClean\WindowsUltraDebloater.ps1` | ~758 lines | Standalone live-OS debloater (no dot-sourced phases) — profiles, restore point, JSON change log + `-Revert` | Live debloat flow |

> **No legacy files remain in this repo.** As of the 2026-07-15 cleanup, every
> `.ps1` file under `isodebloater-phases\` and `rintechtoolkit\toolkit-phases\`
> is dot-sourced by exactly one active entry point. `BakuretsuClean\` is a
> single self-contained script (`WindowsUltraDebloater.ps1`) with no phase
> directory. `Validate-Scripts.ps1` now fails if either stops being true
> (see its "Orphan detection" section) — if you split, rename, or remove a
> phase file, update `Validate-Scripts.ps1`'s `$files` list in the same
> change, and run `Validate-Scripts.ps1` to confirm.
>
> Previously this repo carried ~9,000 lines of dead/orphaned code that looked
> live (an entire duplicate `debloater-phases\` tree, `modules\DebloatOps.ps1`,
> `modules\legacy\`, `config\*.ps1`, plus several orphaned files sitting
> directly inside `isodebloater-phases\` itself — e.g. `08c-ultra.ps1` for a
> "Ultra Micro Mode" that was never wired into `isoDebloater.ps1`'s phase
> list). All of it has been deleted. Ultra Micro Mode is fully retired —
> Micro Mode (`-MicroMode yes`) is the maximum tier now.

### 4. Common Fix Patterns

**Adding a new package to remove:**
- Edit `isodebloater-phases\03-packages.ps1` in the appropriate array
- Standard tier: `$appxPatternsToRemove`, `$capabilitiesToRemove`, `$windowsPackagesToRemove`
- Micro tier: Appended via `if ($DoMicroMode)` block

**Fixing a DISM operation failure:**
- Check `modules\helpers\Helpers-dism.ps1` - `Invoke-DismFailsafe`, `Invoke-DismWithTimeout`, `Invoke-DismRetryGet`
- Most DISM operations go through these wrappers
- If a specific removal is failing, check the `Remove-Packages` function in `isodebloater-phases\03-packages.ps1`

**Fixing an ownership/permission issue:**
- Check `modules\helpers\Helpers-filesystem.ps1` - `Set-Ownership` and `Set-OwnAndRemove` functions
- These use ACL fallback → takeown → icacls chain

**Fixing a registry tweak that doesn't apply:**
- Check `isodebloater-phases\tweaks\05a-tweaks-core.ps1`, `07d-privacy.ps1`, or `08a-micro.ps1` depending on the tier
- Ensure the hive is loaded (zSOFTWARE, zSYSTEM, zNTUSER, etc.) before the reg command
- Registry hives are loaded in `isodebloater-phases\04b-ai-reg.ps1` (the registry loading section)

### 5. Safety / Protected Operations

The following are PROTECTED with explicit confirmation gates for ISO safety:
- **WebView2 removal** - CRITICAL: breaks Office 365, Teams, 100+ apps
- **Print.Fax.Scan removal** (Micro Mode) - CRITICAL: breaks printing
- **Defender removal** - triggers a RED ALERT with phrase-typing confirmation
- **WinSxS cleanup** - runs DISM component cleanup BEFORE aggressive removal

These protections were added in 5 critical safety fixes. Do NOT bypass these confirmation gates.

### 6. When Fixing Bugs

1. Read `docs\MAINTENANCE.md` first for the architecture overview
2. Identify which module contains the broken code using the file map above
3. Read ONLY that module (not the whole project)
4. Make the fix
5. Run `Validate-Scripts.ps1` if possible
6. Do NOT run the actual debloater scripts (require Windows ISO + admin)

### 7. Release Packaging

`.github\workflows\add-release-asset.yml` runs `.github\workflows\doRelease.ps1`
on every published GitHub Release. `doRelease.ps1` zips the current, real
toolkit files (`isoDebloater.ps1`, `modules\`, `isodebloater-phases\`,
`rintechtoolkit\`, `BakuretsuClean\`, `tools\`, docs, etc.) into
`WindowsISOToolkit.zip` and uploads that as the release asset.

**Do not** reintroduce a "generate a standalone isoDebloater.ps1 stub"
step. An earlier version of this workflow hard-coded a ~20-line stub that
downloaded a monolithic `isoDebloaterScript.ps1` from a URL — that file
stopped existing once the project was modularized into
`isodebloater-phases\`, so every release shipped a broken download for
anyone who grabbed `isoDebloater.ps1` directly from the Releases page
instead of cloning/downloading the repo. `isoDebloater.ps1` cannot run
standalone; it dot-sources `modules\Helpers.ps1` and every file in
`isodebloater-phases\` (including its `menu\` and `tweaks\` sub-folders) at
runtime, so any release artifact must ship all of it together.

### 8. Version Info

- Authors: shirayukimikoto, fujiwarasayo
- Created: 2023-11-21
- Major enhancement: 2026-06-01
- Modular refactor: 2026-06-07
- Dead code cleanup + release pipeline fix: 2026-07-15
- License: GPL-3.0 (see LICENSE file)
