# Helpers.ps1 — Thin loader. All helper functions live in modules/helpers/*.ps1
# Splitting keeps each file under ~200 lines for cost-efficient AI editing.
# Load order matters: logging first, then filesystem (used by dism), then the rest.

. "$PSScriptRoot\helpers\Helpers-logging.ps1"
. "$PSScriptRoot\helpers\Helpers-filesystem.ps1"
. "$PSScriptRoot\helpers\Helpers-ui.ps1"
. "$PSScriptRoot\helpers\Helpers-dism.ps1"
. "$PSScriptRoot\helpers\Helpers-cache.ps1"
. "$PSScriptRoot\helpers\Helpers-image.ps1"
