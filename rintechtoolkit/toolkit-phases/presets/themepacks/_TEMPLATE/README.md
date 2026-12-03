# Theme Pack Template (Themed Edition Builder)

Use this with **Customize -> 17. Themed Edition Builder (first-boot)**.

The goal is to make a Windows image *look like another edition* (e.g. "Windows 7
2026 Edition") the same way the modding community does it: harvest loose assets
and apply them offline, then install theming tools and apply a target-compatible
visual style at **first boot**. This avoids swapping system DLLs across versions,
which breaks booting.

## How to use

1. Copy this `_TEMPLATE` folder to a new name, e.g. `Win7-2026`.
2. Drop your files in (all optional - anything missing is just skipped):

```
Win7-2026\
  themepack.json     <- edit name/description and the tools list
  wallpaper.jpg      <- becomes the active desktop background (img0.jpg)
  lockscreen.jpg     <- becomes the active lock screen (img100.jpg)
  user.png           <- default account picture
  themes\            <- your .theme AND its .msstyles (+ any resource subfolders)
  sounds\            <- *.wav  (copied into Windows\Media)
  cursors\           <- *.cur / *.ani
  fonts\             <- *.ttf / *.otf
  tools\             <- silent installers run at first boot (see below)
  extra.cmd          <- (optional) extra commands appended to first boot
```

3. Mount your ISO (main menu -> Source), then run Customize -> 17 and pick the pack.
4. Build the ISO (main menu -> 5). **Test in a VM first.**

## What runs where

- **Offline (now):** wallpaper, lockscreen, user picture, sounds, cursors, fonts,
  and the theme files are copied straight into the mounted image. The wallpaper and
  lockscreen are set as the *active* defaults (not just added as options).
- **First boot (SetupComplete.cmd, SYSTEM):** every installer in `tools\` runs
  silently, then a one-time per-user task is armed.
- **First user logon (RunOnce):** the wallpaper is re-applied in the user context
  and the `.theme` is launched (the Settings window that pops up is auto-closed).

## The theming tools you need (you must supply these binaries)

The window-chrome / Start-menu transformation does NOT come from copied files - it
needs runtime tools. Put the ones you want in `tools\` and list them (with their
correct silent-install switches) in `themepack.json`:

- **SecureUxTheme** (namazso) - lets Windows load unsigned `.msstyles`. Required
  for any custom visual style on Windows 10/11. (Alternative: UltraUXThemePatcher.)
- **OpenShell** - classic / Windows 7 style Start menu.
- **ExplorerPatcher** or **StartAllBack** - restyle the Windows 11/10 taskbar.

> Confirm each tool's real silent-install flags. The values in the example
> `themepack.json` are placeholders.

## Important

- The `.msstyles` in `themes\` must be built for the **target** OS (e.g. a
  "Windows 7 style for Windows 10" msstyles), not copied from a real Win7 ISO.
- Do not put cross-version system DLLs in here. That is exactly what breaks boot.
- Always validate in a VM before using on real hardware.
