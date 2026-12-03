function Invoke-CustomizeConfig {
    param([string]$c)
    switch ($c) {
        "10" {
            if (-not $sourceLoaded) { Write-Host "Load a source ISO first." -ForegroundColor Yellow; return }
            $u = Read-Host "Account name (default: User)"
            if ([string]::IsNullOrWhiteSpace($u)) { $u = "User" }
            $p = Read-Host "Password (Enter=blank for no password)"
            $cn = Read-Host "Computer name (default: CustomPC)"
            if ([string]::IsNullOrWhiteSpace($cn)) { $cn = "CustomPC" }
            $fullyUnattend = Read-Host "Fully unattended setup? (skip EULA, OOBE screens) [y/N]"
            $skipUserOOBE = if ($fullyUnattend -match '^[yY](es)?$') { "true" } else { "false" }
            $hideEULA = if ($fullyUnattend -match '^[yY](es)?$') { "true" } else { "false" }
            # Sanitize for XML
            $u  = [System.Security.SecurityElement]::Escape($u)
            $cn = [System.Security.SecurityElement]::Escape($cn)
            $p  = [System.Security.SecurityElement]::Escape($p)
            # Detect architecture
            if ($isWIM -and $imageMounted) { $procArch = Get-ImageArchitecture $mountDir }
            elseif ($isWIM -and $wimPath) { $procArch = Get-WimArchitecture $wimPath $sourceIndex }
            else { $procArch = "amd64" }
            
            $pwBlock = ""
            if ($p) {
                $pwBlock = @"
<Password><Value>$p</Value><PlainText>true</PlainText></Password>
"@
            }
            
            $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
    <settings pass="oobeSystem">
        <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="$procArch" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
            <OOBE>
                <SkipUserOOBE>$skipUserOOBE</SkipUserOOBE>
                <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
                <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
                <HideLocalAccountScreen>false</HideLocalAccountScreen>
                <HideEULAPage>$hideEULA</HideEULAPage>
                <NetworkLocation>Home</NetworkLocation>
            </OOBE>
            <UserAccounts>
                <LocalAccounts>
                    <LocalAccount wcm:action="add">
                        <Name>$u</Name>
                        <DisplayName>$u</DisplayName>
                        <Group>Administrators</Group>
                        $pwBlock
                    </LocalAccount>
                </LocalAccounts>
            </UserAccounts>
        </component>
    </settings>
    <settings pass="specialize">
        <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="$procArch" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <ComputerName>$cn</ComputerName>
        </component>
    </settings>
</unattend>
"@
            # Use UTF-8 without BOM (Windows Setup may reject BOM-prefixed XML)
            $utf8NoBom = New-Object System.Text.UTF8Encoding $false
            [System.IO.File]::WriteAllText((Join-Path $destDir "autounattend.xml"), $xml, $utf8NoBom)
            Write-Host "[OK] autounattend.xml created" -ForegroundColor Green
            if ([string]::IsNullOrWhiteSpace($p)) {
                Write-Host "[!] CRITICAL: Blank password + admin account + auto-skip = unprotected system on first boot!" -ForegroundColor Red
            } else {
                Write-Host "[!] Passwords are stored in plaintext. Do not share the ISO with untrusted parties." -ForegroundColor Yellow
            }
        }
    }
}