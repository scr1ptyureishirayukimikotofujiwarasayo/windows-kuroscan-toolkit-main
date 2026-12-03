# tools/06a-wim-ops.ps1 — WIM management tools (info, export, rename, delete, optimize, split)

function Invoke-ToolWIM {
    param([string]$c)
    switch ($c) {
        "1" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            Write-Host "Reading WIM info..." -ForegroundColor DarkGray
            & dism /get-wiminfo /wimfile:$wimPath /english 2>&1 | Write-Host
        }
        "2" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            Write-Host "Exporting selected edition..." -ForegroundColor DarkGray
            $ts = Get-Date -Format 'yyyyMMdd_HHmmss'
            $out = Join-Path $toolkitRoot "exported_index${sourceIndex}_${ts}.wim"
            dism /Export-Image /SourceImageFile:$wimPath /SourceIndex:$sourceIndex /DestinationImageFile:$out /Compress:max 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path $out)) { Write-Host "[OK] $out" -ForegroundColor Green }
            else { Write-Host "[!] Export failed" -ForegroundColor Red; EL "WIM export failed" "ERROR" }
        }
        "3" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            $idx = Read-Host "Index to rename"; $nm = Read-Host "New name"
            if ($idx -and $nm) {
                Write-Host "Renaming index..." -ForegroundColor DarkGray
                dism /Set-ImageInfo /ImageFile:$wimPath /Index:$idx /Name:"$nm" 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0) { Write-Host "[OK] Renamed" -ForegroundColor Green }
                else { Write-Host "[!] Rename failed" -ForegroundColor Red }
            }
        }
        "4" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            $idx = Read-Host "Index to delete"
            if ($idx) {
                Write-Host "[!] This will permanently delete edition index $idx from the WIM." -ForegroundColor Yellow
                $confirm = Read-Host "  Are you sure? [y/N]"
                if ($confirm -notmatch '^[yY](es)?$') { Write-Host "  Delete cancelled." -ForegroundColor DarkGray; return }
                Write-Host "Deleting index..." -ForegroundColor DarkGray
                dism /Delete-Image /ImageFile:$wimPath /Index:$idx 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0) { Write-Host "[OK] Deleted" -ForegroundColor Green }
                else { Write-Host "[!] Delete failed" -ForegroundColor Red }
            }
        }
        "5" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            Write-Host "Exporting selected edition with max compression..." -ForegroundColor DarkGray
            $ts = Get-Date -Format 'yyyyMMdd_HHmmss'
            $out = Join-Path $toolkitRoot "compressed_index${sourceIndex}_${ts}.wim"
            dism /Export-Image /SourceImageFile:$wimPath /SourceIndex:$sourceIndex /DestinationImageFile:$out /Compress:max /CheckIntegrity 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path $out)) { Write-Host "[OK] $([math]::Round((Get-Item $out).Length/1MB,1)) MB -> $out" -ForegroundColor Green }
            else { Write-Host "[!] Export failed" -ForegroundColor Red; EL "WIM compress export failed" "ERROR" }
        }
        "6" {
            if (-not $wimPath -or -not (Test-Path $wimPath)) { Write-Host "No WIM loaded." -ForegroundColor Yellow; return }
            $sz = Read-Host "Split size in MB (default 4000)"
            if ([string]::IsNullOrWhiteSpace($sz)) { $sz = "4000" }
            $ts = Get-Date -Format 'yyyyMMdd_HHmmss'
            Write-Host "Splitting WIM..." -ForegroundColor DarkGray
            dism /Split-Image /ImageFile:$wimPath /SWMFile:"$toolkitRoot\install_${ts}.swm" /FileSize:$sz 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) { Write-Host "[OK] Split complete -> install_${ts}.swm, install_${ts}2.swm, ..." -ForegroundColor Green }
            else { Write-Host "[!] Split failed" -ForegroundColor Red }
        }
    }
}
