# Windows ISO Toolkit - Maintenance & Debugging Guide

This guide explains how to fix, extend, and debug the Windows ISO Toolkit.

## Architecture Overview

**This document was rewritten on 2026-07-15 to match the actual modular
architecture.** The previous version described a pre-refactor monolith
(`modules\DebloatOps.ps1` + `config\*.ps1`) that had already been marked
"LEGACY — not dot-sourced" in `AGENTS.md` for over a month. That stale
architecture diagram, plus ~9,000 lines of orphaned duplicate phase files
that were never deleted after each split, is exactly the kind of drift this
document exists to prevent. All of that dead code has now been deleted —
see `AGENTS.md`'s file-map note for the full list of what was removed.

```
isoDebloater.ps1 (~260 lines - orchestrator: param block, phase loop, crash trap)
├── dot-sources (per phase, in isoDebloater.ps1's $phaseList) ──> isodebloater-phases\*.ps1
│     ├── 02a-menu.ps1        thin wrapper ──> dot-sources menu\02a-menu-modes.ps1, menu\02a-menu-confirmations.ps1
│     └── 05-tweaks.ps1       thin wrapper ──> dot-sources tweaks\05a-tweaks-core.ps1, tweaks\05b-tweaks-tasks.ps1
└── dot-sourced by 00-init.ps1 ──> modules\Helpers.ps1 (10 lines - thin loader)
      └── dot-sources ──> modules\helpers\Helpers-logging.ps1
      └── dot-sources ──> modules\helpers\Helpers-filesystem.ps1
      └── dot-sources ──> modules\helpers\Helpers-ui.ps1
      └── dot-sources ──> modules\helpers\Helpers-dism.ps1
      └── dot-sources ──> modules\helpers\Helpers-cache.ps1
      └── dot-sources ──> modules\helpers\Helpers-image.ps1
```

There is no `config\` directory and no `modules\DebloatOps.ps1` -- package
lists live directly in `isodebloater-phases\03-packages.ps1`, service lists
in `isodebloater-phases\06-services.ps1`, and task/WinSxS lists in
`isodebloater-phases\tweaks\05b-tweaks-tasks.ps1` and `07c-winsxs.ps1`.

### Key Design Principle
The modules use PowerShell **dot-sourcing** (`. "path\to\file.ps1"`), which means all functions and variables defined in modules are available in the main script's scope. There is NO module export/import - everything shares scope.

This means:
- `$script:logFilePath` defined in `isoDebloater.ps1` is visible in ALL modules
- Helper functions like `Write-Log` are available everywhere after dot-sourcing
- Config arrays like `$appxPatternsToRemove` (defined in `03-packages.ps1`) are shared

### Keeping this file map honest
Every `.ps1` file under `isodebloater-phases\` and `rintechtoolkit\toolkit-phases\`
must be reachable from its entry point's dot-source chain. `BakuretsuClean\` is a
single standalone script with no phase directory. `Validate-Scripts.ps1` enforces
this automatically -- it scans those two directories and fails if it finds a
`.ps1` file that isn't in its own tracked file list (which mirrors the real
dot-source chains). If you add, split, or rename a phase file, update
`Validate-Scripts.ps1`'s `$files` list in the same change, then re-run it to
confirm there are no orphans before committing.

## File Reference Map

See `AGENTS.md`'s "Module File Map" table for the authoritative, line-count-annotated
list of every active file. The summary below covers what's inside each one.

### isoDebloater.ps1 - Main Orchestrator (~260 lines)
Param block + admin elevation check + ASCII banner, a global crash trap, the
`$phaseList` array (one entry per `isodebloater-phases\*.ps1` file, in
execution order), and the phase-execution loop (dot-sources each phase file,
times it, and offers skip/exit on failure).

### modules\helpers\*.ps1 - Utility Functions
| Function | File | Purpose | When Broken |
|----------|------|---------|-------------|
| `Write-Log` | Helpers-logging.ps1 | Logs to script_log.txt | No logs appearing |
| `Write-ErrorLog` | Helpers-logging.ps1 | Structured error logging | Missing error details |
| `Write-ErrorSummary` | Helpers-logging.ps1 | End-of-run summary | Summary not generated |
| `Set-Ownership` | Helpers-filesystem.ps1 | File/registry ownership (ACL → icacls) | Access denied errors |
| `Set-OwnAndRemove` | Helpers-filesystem.ps1 | Force-delete with ownership | "Cannot remove" errors |
| `Remove-FilesParallel` | Helpers-filesystem.ps1 | Runspace-based parallel batch deletion | Slow bulk deletes |
| `Get-Confirmation` | Helpers-ui.ps1 | Y/n prompt with default | Prompt issues |
| `Get-ParameterValue` | Helpers-ui.ps1 | Param/prompt/default resolver | Parameter handling |
| `Remove-TempFiles` | Helpers-ui.ps1 | Final cleanup | Leftover temp files |
| `Start/Stop-SkipWatcher`, `Should-Skip` | Helpers-ui.ps1 | Skip state management ('S' key) | Skip not working |
| `Invoke-DismFailsafe` | Helpers-dism.ps1 | PS cmdlet → DISM CLI fallback | DISM operations failing |
| `Clear-MountPoint` | Helpers-dism.ps1 | Aggressive mount cleanup (4 methods) | "Mount directory in use" errors |
| `Invoke-DismWithTimeout` | Helpers-dism.ps1 | Retry-wrapped DISM (2 attempts, no enforced timeout) | DISM hangs/failures |
| `Invoke-DismRetryGet` | Helpers-dism.ps1 | Retry for "file in use" errors | DISM busy errors |
| `Wait-ForDismIdle`, `Get-CachedAppxPackages` | Helpers-cache.ps1 | AppX package cache to avoid repeat DISM queries | Slow repeated queries |
| `Test-InternetConnection` | Helpers-image.ps1 | TCP connect test | oscdimg download fails |
| `Get-WimDetails` | Helpers-image.ps1 | Build + language from WIM | Wrong version detected |
| `Get-ImageIndex` | Helpers-image.ps1 | WIM index enumeration | "Index not found" errors |

`Select-ISOFile` (GUI file picker) is defined in `isodebloater-phases\00-init.ps1`.

### isodebloater-phases\*.ps1 - Feature Removal Operations
Each removal/tweak feature lives in its own numbered phase file (see
`AGENTS.md`'s file map table for the full list and line counts):
`03-packages.ps1` (AppX/Capability/WindowsPackage removal engine + lists),
`04a-onedrive-edge.ps1` (OneDrive + Edge), `04b-ai-reg.ps1` (AI/Copilot +
registry hive loading), `tweaks\05a-tweaks-core.ps1` /
`tweaks\05b-tweaks-tasks.ps1` (registry tweaks + task GUID cleanup),
`06-services.ps1` (services + performance + Widgets + Hyper-V + WU disable),
`07a-defender.ps1` (Defender), `07b-tasks.ps1` (extra scheduled tasks),
`07c-winsxs.ps1` (conservative WinSxS cleanup), `07d-privacy.ps1` (privacy),
`08a-micro.ps1` (Micro Mode: WinRE, WU strip, fonts, deep WinSxS).

Package/service/task lists are plain PowerShell arrays defined directly in
these files (e.g. `$appxPatternsToRemove` in `03-packages.ps1`) -- there is
no separate `config\` directory.

## Common Fix Procedures

### 1. "Adding a package to the removal list"
1. Open `isodebloater-phases\03-packages.ps1`
2. Find the appropriate array:
   - `$appxPatternsToRemove` for AppX/Microsoft Store packages
   - `$capabilitiesToRemove` for Windows capability features
   - `$windowsPackagesToRemove` for Windows package features
3. Add a new line: `"Package.Name.Pattern*",`
4. For Micro mode-only additions, add to the `if ($DoMicroMode) { ... }` block further down the same file

### 2. "A feature removal is failing or breaking things"
1. Identify which feature: Edge/OneDrive (`04a-onedrive-edge.ps1`), AI (`04b-ai-reg.ps1`), Defender (`07a-defender.ps1`), Widgets/Hyper-V/WU (`06-services.ps1`)
2. Open the relevant `isodebloater-phases\*.ps1` file directly -- each is already scoped to one feature area
3. Fix the DISM commands or registry keys within that file
4. Do NOT read the entire project - just the relevant phase file(s)

### 3. "DISM operations timeout or hang"
1. Check `modules\helpers\Helpers-dism.ps1` → `Invoke-DismWithTimeout` function
2. Default timeout is 600 seconds (10 minutes)
3. ESD conversion uses a longer timeout (see `isodebloater-phases\09b-export.ps1`)
4. Increase the `-TimeoutSeconds` parameter for slow operations

### 4. "Access denied when removing files/directories"
1. Check `modules\helpers\Helpers-filesystem.ps1` → `Set-Ownership` and `Set-OwnAndRemove`
2. The ownership chain is: direct delete → ACL method → takeown/icacls fallback
3. If both fail, the path might be locked by a running process
4. Run `Cleanup.bat` to unmount/kill processes before retrying

### 5. "Registry tweaks not applying after install"
1. Verify the hive path format: All offline hives use `HKLM\zSOFTWARE`, `HKLM\zSYSTEM`, `HKLM\zNTUSER`, etc.
2. These hives are loaded in `isodebloater-phases\04b-ai-reg.ps1` (the registry loading section)
3. Make sure the reg command uses the `z` prefix: `HKLM\zSYSTEM\...` not `HKLM\SYSTEM\...`

### 6. "Script crashes during package removal"
1. Check `isodebloater-phases\03-packages.ps1` → `Remove-Packages` function
2. The function caches all packages ONCE (via `Get-CachedAppxPackages` for AppX), then filters by pattern
3. If caching fails (DISM error), the function returns early
4. Check the error log in `logs\ErrorLogs\errors_*.log`

### 7. "ISO health check reports damaged component store"
1. The health check (`isodebloater-phases\09a-health.ps1`) runs a multi-pass repair:
   - `/StartComponentCleanup /ResetBase`
   - `RestoreHealth` from backup ISO
   - Backup ISO + Windows Update
   - Windows Update only
2. If all passes fail, the script asks whether to export anyway
3. Common cause: Micro Mode's deep WinSxS patterns (`isodebloater-phases\08a-micro.ps1`) stripped too aggressively
4. Fix: comment out the offending pattern in that file's WinSxS pattern list

## Safe Testing Procedure

**NEVER test changes on a production ISO first.** Use a disposable VM or a copy.

1. Make your code change in the appropriate module
2. Run `Validate-Scripts.ps1` to check syntax:
   ```powershell
   .\Validate-Scripts.ps1 -Verbose
   ```
3. Test with a small Windows ISO in a VM
4. Check `logs\script_log.txt` for operation details
5. Check `logs\ErrorLogs\errors_*.log` for errors
6. Install the ISO in a VM to verify it boots

## Error Log Locations

| Log | Path | Content |
|-----|------|---------|
| Main log | `logs\script_log.txt` | All operations, DISM output, timestamps |
| Error log | `logs\ErrorLogs\errors_<timestamp>.log` | Structured errors with severity levels |
| Error summary | `logs\ErrorLogs\summary_<timestamp>.txt` | End-of-run error/warning/skip counts |
| Transcript | `%TEMP%\transcript_*.txt` | Full terminal session transcript |

## Protected Operations (DO NOT bypass guards)

These operations have explicit safety gates. Bypassing them can produce unbootable ISOs:

1. **WebView2 removal** - protected for ALL Windows versions
2. **Print.Fax.Scan** (Micro) - has a warning dialog and `-DefaultValue $false`
3. **Defender removal** - RED ALERT with phrase-typing double confirmation
4. **WinSxS cleanup** - runs DISM component cleanup BEFORE aggressive removal
5. **LTSC servicing stack** - auto-skipped with "LTSC GUARD"

## Version History

- **2023-11-21**: Original creation (monolithic script)
- **2026-06-01**: Enhanced with service disabling, WinSxS, Defender, HyperV, Widgets
- **2026-06-07**: 5 critical safety fixes applied; monolithic refactored into modules
- **2026-07-15**: Removed ~9,000 lines of dead/orphaned code (duplicate `debloater-phases\`
  tree, `modules\DebloatOps.ps1`, `modules\legacy\`, `config\*.ps1`, and several
  orphaned files inside `isodebloater-phases\` itself, including the never-wired-in
  `08c-ultra.ps1` "Ultra Micro Mode"). Fixed the release pipeline
  (`.github\workflows\doRelease.ps1`) which was shipping a broken standalone
  `isoDebloater.ps1` stub to every GitHub Release. Added CI validation
  (`.github\workflows\validate-scripts.yml`) and orphan-file detection to
  `Validate-Scripts.ps1`. This document was rewritten to match the current
  modular architecture.
