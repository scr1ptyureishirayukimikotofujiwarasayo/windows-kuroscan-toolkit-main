# tools/06b-usb-health.ps1 — USB Health Check (removed ISO-to-USB copy)
# This section has been removed as it duplicates functionality found in tools like Rufus,
# and the implementation was incomplete (only file copy, not bootable media creation).
# For creating bootable USBs, use a dedicated tool.
#
# Original function logic (removed):
# - Mounts ISO
# - Checks available USB space against ISO size
# - Copies ISO contents to USB drive
# - Does NOT create a bootable USB sector or partition scheme.
#
# Please use a tool like Rufus or Ventoy for bootable USB creation.

function Invoke-USBHealth {
    Write-Host "`nUSB Health Check is currently unavailable." -ForegroundColor Yellow
    Write-Host "This feature has been removed as it duplicated deployment tools like Rufus." -ForegroundColor Yellow
    Write-Host "Please use a dedicated tool for creating bootable USB media." -ForegroundColor Yellow
}