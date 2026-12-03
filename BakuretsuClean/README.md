# BakuretsuClean

Small, reversible debloater for an already-installed Windows 10/11 system.

It removes a curated set of consumer apps, applies privacy policies, and disables a short list of telemetry services and scheduled tasks. One script, no external modules, no dot-sourced phases.

## Requirements

- Windows 10 22H2 (build 19041 or newer) or Windows 11 (x64/ARM64). Older builds abort with a message.
- Windows PowerShell 5.1 or later
- Administrator rights (the script prompts for elevation)
- A system restore point is created after you confirm the plan, unless `-NoRestorePoint` is used. If System Restore was off, the script warns, enables it, and turns it off again on `-Revert`. If System Restore is blocked by policy, the tool warns and continues.

## Quick start

1. Right-click `RunDebloater.bat` and choose **Run as administrator** (or just double-click; the script elevates itself). Launch it from the account you want to clean: the launcher's SID is passed through elevation so per-user changes still target that account.
2. Review the plan, the target names, and any profile warnings.
3. Confirm, wait for the restore point, then reboot when finished.

If UAC elevates with a **different** administrator's credentials (over-the-shoulder elevation), only machine-wide parts run: HKLM policies, provisioned AppX removal, services, and tasks. HKCU policies, current-user AppX removal, OneDrive, and user temp are skipped with a loud warning. Re-run from the target account for a full clean.

PowerShell examples:

```powershell
# Preview only - changes nothing and writes nothing to disk
powershell -NoProfile -ExecutionPolicy Bypass -File .\WindowsUltraDebloater.ps1 -Profile Balanced -DryRun

# Apply Balanced without prompts
powershell -NoProfile -ExecutionPolicy Bypass -File .\WindowsUltraDebloater.ps1 -Profile Balanced -Yes

# Undo the newest change log
powershell -NoProfile -ExecutionPolicy Bypass -File .\WindowsUltraDebloater.ps1 -Revert
```

## Profiles

Targets are "up to" counts; missing packages, services, and tasks on a given build are skipped. AppX and registry counts include Windows 11-only entries, so a Windows 10 machine plans fewer.

| Profile | AppX | Services | Tasks | Registry values | Intended for |
|---|---:|---:|---:|---:|---|
| **Safe** (default) | 6 | 3 | 10 | 13 | Obvious consumer junk plus ads/suggestions. Minimal risk. |
| **Balanced** | 20 | 9 | 19 | 37 | Safe plus telemetry/privacy policies and more consumer apps. |
| **Aggressive** | 37 | 20 | 32 | 46 | Balanced plus Xbox, consumer Teams, Phone Link, Copilot/Recall, and more. |

Notable inclusions:

- **Safe:** Clipchamp, Bing News/Weather, Solitaire, Tips, Feedback Hub.
- **Balanced:** Mail/Calendar, Maps, People, Skype, Office Hub, Movies & TV, 3D Viewer, Alarms, Dev Home.
- **Aggressive:** Xbox apps/overlays (including Xbox TCUI), consumer Teams, Phone Link, Copilot app, Quick Assist, Get Help, Family, new Outlook.

Never removed: Store, Calculator, Photos, Notepad, Terminal, Paint, Snipping Tool, Camera, Media Player, Cortana host, codecs, VCLibs/.NET/UI.Xaml/WindowsAppRuntime frameworks, shell/search hosts, Windows Security, or Xbox Identity Provider.

### Aggressive profile warnings

- Xbox sign-in, Game Pass, and multiplayer services (`XblAuthManager`, `XblGameSave`, `XboxNetApiSvc`) are disabled and Xbox TCUI is removed. The `XboxGipSvc` controller driver service is left alone so controllers keep working.
- Location services are turned off. Automatic time zone can stop updating.
- Windows Error Reporting (crash reporting) is disabled.
- Consumer `MicrosoftTeams` is removed; the work/school `MSTeams` package is not touched.
- Background-app policy is not changed.

Registry profiles:

- **Safe:** advertising ID, consumer features, Start suggestions, tailored experiences, Spotlight.
- **Balanced:** `AllowTelemetry=1`, web/Bing search off, activity history off, error reporting, delivery optimization peer mode off, location/Find My Device, Copilot/Recall policies (Windows 11).
- **Aggressive:** clipboard history/sync, ink workspace, search suggestions, Copilot app removal policy (Windows 11).

Services are set to Manual (Safe/Balanced) or Disabled (Aggressive) and their previous start type is recorded. `lfsvc` stays Manual even in Aggressive. Windows Update, Defender, BITS, RPC, networking, audio, and the Print Spooler are never touched.

## Parameters

| Parameter | Description |
|---|---|
| `-Profile Safe\|Balanced\|Aggressive` | Change set to apply. Default: `Safe`. |
| `-DryRun` | Print every would-be change and modify nothing. Creates no log directory, transcript, or change log; output goes to the console only. |
| `-Revert` | Replay a change log from `-LogDir` (newest completed one by default). |
| `-NoRestorePoint` | Skip restore point creation. |
| `-Yes` | Skip confirmations (also auto-selects the newest usable log on `-Revert`). |
| `-RemoveOneDrive` | Opt-in: uninstall OneDrive for the current user. |
| `-LogDir <path>` | Log/change-log directory. Default: `%ProgramData%\BakuretsuClean\logs`. |

`-WhatIf` is not implemented; use `-DryRun`.

## OneDrive (opt-in)

`-RemoveOneDrive` refuses to run when OneDrive Known Folder Move is active (Desktop/Documents/Pictures redirected into OneDrive, or an account under `HKCU\Software\Microsoft\OneDrive\Accounts` with a `UserFolder` value). Move the folders back to local paths in OneDrive settings first. There is no force switch. The original User Shell Folders values are recorded in the change log before uninstalling.

## Revert and logs

Every registry value, service start type, and task state is written to `changes-<timestamp>-<pid>.json` (atomic temp file plus rename) and a timestamped `.log` transcript is written next to it. Transcripts and change logs are pruned to the newest 10 of each kind.

A change log carries `status`: `running`, `completed`, or `cancelled`. `-Revert` walks logs newest-first, skips unreadable ones with a warning, and prefers the newest `completed` log that actually contains change records.

`-Revert` restores registry values, service start types (including delayed auto-start, and starts services that were stopped), and scheduled task states. Empty registry keys that the tool itself created are removed. AppX packages cannot be restored automatically: the script tries `Add-AppxPackage -Register` on the recorded manifest and only suggests the Store if that fails. Provisioned packages must be re-added with DISM or the Store. OneDrive must be reinstalled manually. Temp/cache cleanup is a deletion and is not reversible.

After a clean revert the log is renamed to `changes-*.json.reverted` so it is not replayed again (the `.reverted` files are excluded from selection). A failed revert keeps its log so it can be retried. If System Protection was off before the original run, revert turns it off again for `C:\`.

The restore point created at the start of a run remains available in System Restore.

## Exit codes

| Code | Meaning |
|---:|---|
| 0 | Finished with no failures (or `-DryRun` completed). |
| 1 | At least one `[FAIL]` occurred. |
| 2 | Cancelled at a prompt, or no interactive console was attached. |

`RunDebloater.bat` reports this code. When the script self-elevates, it waits for the elevated process and returns that process's exit code.

## What it does not do

- **Microsoft Edge is never removed.** It is a core component; removing it breaks WebView2, the Store, and Windows Update.
- **OneDrive is opt-in only** (`-RemoveOneDrive`). It is never removed by a profile.
- It does not disable Windows Update, Defender, BITS, RPC, networking, audio, or printing.
- It does not remove framework/runtime packages, the Store, or shell experience hosts.
- It does not edit the ISO; use `isoDebloater.ps1` for that.

`cleanup.bat` removes transcript logs and scoped `.reg` files, keeps change logs and `.reverted` archives by default, and reports delete failures. Use `cleanup.bat /all` to delete change logs as well.

## License

GPL-3.0 - see the repository [LICENSE](../LICENSE).
