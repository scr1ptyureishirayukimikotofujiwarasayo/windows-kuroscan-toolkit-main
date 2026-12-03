# Helpers-image.ps1 — Internet check, WIM/image info functions

# Function to check internet connection
function Test-InternetConnection {
    param (
        [int]$maxAttempts = 3,
        [int]$retryDelay = 5,
        [string]$hostname = "1.1.1.1",
        [int]$port = 53,
        [int]$timeout = 5000
    )
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        try {
            $client = [Net.Sockets.TcpClient]::new()
            try {
                if ($client.ConnectAsync($hostname, $port).Wait($timeout)) {
                    $client.Close()
                    return $true
                }
            }
            finally {
                if ($client) { $client.Dispose() }
            }
        } catch {}
        Write-Host "Internet connection not available, Trying in $retryDelay seconds..."
        Start-Sleep -Seconds $retryDelay
    }
    Write-Host "`nInternet connection not available after $maxAttempts attempts." -ForegroundColor Red
    Write-Host "A working internet connection is required to download oscdimg.exe."
    Write-Host "Check your connection and try again."
    while ($true) {
        if ($noPrompt) {
            Write-Host "No internet and -noPrompt active - cannot proceed." -ForegroundColor Red
            Remove-TempFiles
            Exit
        }
        $internetChoice = Read-Host -Prompt "`nPress 't' to try again or 'q' to quit"
        switch ($internetChoice.ToLower()) {
            't' { return Test-InternetConnection @PSBoundParameters }
            'q' {
                Remove-TempFiles
                Exit
            }
            default { Write-Host "Invalid input. Enter 't' or 'q'." }
        }
    }
}

# Image Info Function
function Get-WimDetails {
    param ( [Parameter(Mandatory = $true)][string]$MountPath )
    try {
        $out = dism /Image:"$MountPath" /Get-Intl /English | Out-String
        Write-Log -msg "DISM Output for Get-WimDetails:`n$out"
        $buildMatch = [regex]::Match($out, 'Image Version: \d+\.\d+\.(\d+)\.\d+')
        $langMatch = [regex]::Match($out, '(?i)Default\s+system\s+UI\s+language\s*:\s*([a-zA-Z]{2,}-[a-zA-Z]{2,})')
        $isError = $out -match 'Error: (87|0xc1510115)|The specified image is invalid'
        [PSCustomObject]@{
            BuildNumber = if ($buildMatch.Success -and -not $isError) { $buildMatch.Groups[1].Value } else { $null }
            Language = if ($langMatch.Success -and -not $isError) { $langMatch.Groups[1].Value } else { $null }
        }
    }
    catch {
        Write-Host "Failed to get WIM info: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

# Get Image Index Function
function Get-ImageIndex {
    param ( [Parameter(Mandatory = $true)][string]$ImagePath )
    try {
        $global:LASTEXITCODE = 0
        $out = & dism.exe /get-wiminfo /wimfile:"$ImagePath" /english 2>$null
        Write-Log -msg "DISM Output for Get-ImageIndex:`n$out"
        if ($LASTEXITCODE -ne 0) { throw "DISM failed to read image file: $ImagePath" }
        if ($out -is [string]) {
            $out = @($out -split '\n')
        } else {
            $out = @($out)
        }
        $images = @()
        $indexPattern = "Index\s*:\s*(\d+)"
        $namePattern = "Name\s*:\s*(.+)"
        for ($i = 0; $i -lt $out.Count; $i++) {
            if ($out[$i] -match $indexPattern) {
                $index = $matches[1]
                for ($j = $i + 1; $j -lt [Math]::Min($i + 5, $out.Count); $j++) {
                    if ($out[$j] -match $namePattern) {
                        $name = $matches[1].Trim()
                        $images += [PSCustomObject]@{
                            Index = [int]$index
                            ImageName = $name
                        }
                        break
                    }
                }
            }
        }
        return $images
    }
    catch {
        Write-Log -msg "Failed to get image information: $($_.Exception.Message)"
        return $null
    }
}

# Select-ISOFile is defined in 00-init.ps1 (with proper enum comparison).
# The version below is kept as a fallback only -- the init phase overwrites it.
