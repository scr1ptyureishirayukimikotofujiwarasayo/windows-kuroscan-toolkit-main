# 06-menu-tools.ps1 — Tools menu router
# Tool implementations live in toolkit-phases/tools/06[a-d]-*.ps1
# Split for AI editing efficiency — each sub-file is ~100-200 lines.

. "$PSScriptRoot\tools\06a-wim-ops.ps1"
. "$PSScriptRoot\tools\06b-usb-health.ps1"
. "$PSScriptRoot\tools\06c-donor-repair.ps1"
. "$PSScriptRoot\tools\06d-donor-recover.ps1"
. "$PSScriptRoot\tools\06e-donor-compare.ps1"
. "$PSScriptRoot\tools\06f-driver-export.ps1"
. "$PSScriptRoot\tools\06g-customize-standalone.ps1"
. "$PSScriptRoot\tools\06h-donor-standalone.ps1"

function Menu-Tools {
    while ($true) {
        $c = Show-Menu "Tools" @(
            "WIM info (list editions)",
            "Export selected edition to new WIM",
            "Rename edition index",
            "Delete edition index",
            "Recompress WIM (max compress)",
            "Split WIM for FAT32 USB",
            "ISO to USB",
            "Health check & repair",
            "Donor: Repair image (6-pass)",
            "Donor: Restore features",
            "Donor: Recover WinRE",
            "Donor: Recover WinPE & Boot",
            "Donor: Comparison scanner (diff audit)",
            "Donor: Restore DLLs (missing only)",
            "Export drivers from ISO to folder",
            "Export system drivers to ISO (no mount)",
            "--- Customize ISO (no mount) ---",
            "Set desktop wallpaper",
            "Set lockscreen wallpaper",
            "OEM branding (logo + name)",
            "Inject file into image",
            "Create autounattend.xml",
            "Set user account picture",
            "Add custom theme (.theme)",
            "Add sound scheme (.wav)",
            "Merge folder into image",
            "--- Donor repair (no mount) ---",
            "Donor: Repair image (6-pass)",
            "Donor: Restore DLLs",
            "Donor: Recover WinRE",
            "Donor: Recover WinPE & Boot"
        )
        switch ($c) {
            { $_ -in '1','2','3','4','5','6' } { Invoke-ToolWIM $c }
            { $_ -in '7','8' }                 { Invoke-USBHealth }
            { $_ -in '9','10','14' }            { Invoke-ToolDonorRepair $c }
            { $_ -in '11','12' }               { Invoke-ToolDonorRecover $c }
            "13"                               { Invoke-DonorCompare }
            "15"                               { Invoke-DriverExportStandalone }
            "16"                               { Invoke-SystemDriversToISO }
            "17"                               { break }  # separator
            "18"                               { Invoke-StandaloneWallpaper }
            "19"                               { Invoke-StandaloneLockscreen }
            "20"                               { Invoke-StandaloneOEMBranding }
            "21"                               { Invoke-StandaloneFileInject }
            "22"                               { Invoke-StandaloneAutounattend }
            "23"                               { Invoke-StandaloneUserPicture }
            "24"                               { Invoke-StandaloneTheme }
            "25"                               { Invoke-StandaloneSoundScheme }
            "26"                               { Invoke-StandaloneFolderMerge }
            "27"                               { break }  # separator
            "28"                               { Invoke-StandaloneDonorRepair }
            "29"                               { Invoke-StandaloneDLLRestore }
            "30"                               { Invoke-StandaloneWinRERecovery }
            "31"                               { Invoke-StandaloneWinPERecovery }
            "B"                                { return }
        }
    }
}
