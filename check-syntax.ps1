param([string]$Path)
$errors = @()
$content = Get-Content $Path -Raw
[System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$null, [ref]$errors)
if ($errors.Count -gt 0) {
    foreach ($e in $errors) {
        Write-Host "Line $($e.Extent.StartLineNumber): $($e.Message)"
    }
} else {
    Write-Host "No syntax errors found"
}
