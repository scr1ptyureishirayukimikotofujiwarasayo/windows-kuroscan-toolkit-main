# Helpers-filesystem.ps1 — File/directory ownership, deletion helpers

# Set Ownership Permissions
function Set-Ownership {
    param([string]$Path, [string[]]$Registry)
    if ($Path) {
        try {
            $FullPath = [System.IO.Path]::GetFullPath($Path)
            if (-not (Test-Path -Path $FullPath)) { return $true }
            $IsFolder = (Get-Item $FullPath).PSIsContainer
            try {
                $Acl = Get-Acl $FullPath
                $Acl.SetOwner([System.Security.Principal.NTAccount]"Administrators")
                $CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
                $AccessRule = New-Object System.Security.AccessControl.FileSystemAccessRule($CurrentUser, "FullControl", $(if ($IsFolder) {[System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit} else {[System.Security.AccessControl.InheritanceFlags]::None}), "None", "Allow")
                $Acl.SetAccessRule($AccessRule)
                Set-Acl -Path $FullPath -AclObject $Acl
                if ($IsFolder) { Get-ChildItem -Path $FullPath -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                        try { $ChildAcl = Get-Acl $_.FullName
                            $ChildAcl.SetOwner([System.Security.Principal.NTAccount]"Administrators")
                            $ChildAcl.SetAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($CurrentUser, "FullControl", "Allow")))
                            Set-Acl -Path $_.FullName -AclObject $ChildAcl
                        }
                        catch {}
                    }
                }
                Write-Log -msg "[ACL] Set ownership for: $FullPath"
                return $true
            }
            catch { Write-Log -msg "ACL method failed for: $FullPath"
                try {
                    & icacls.exe "$FullPath" /setowner "Administrators" /T /C 2>&1 | Out-Null
                    & icacls.exe "$FullPath" /grant "${CurrentUser}:(F)" /T /C 2>&1 | Out-Null
                    & icacls.exe "$FullPath" /grant "Administrators:(F)" /T /C 2>&1 | Out-Null
                    Write-Log -msg "[icacls] Set ownership for: $FullPath"
                    return $true
                }
                catch { Write-Log -msg "icacls fallback failed for: $FullPath - $($_.Exception.Message)"; return $false }
            }
        }
        catch { Write-Log -msg "Failed to own path: $Path - $($_.Exception.Message)"; return $false }
    }
    if ($Registry) {
        try {
            $sid = (New-Object System.Security.Principal.NTAccount("BUILTIN\Administrators")).Translate([System.Security.Principal.SecurityIdentifier])
            $rule = New-Object System.Security.AccessControl.RegistryAccessRule("Administrators", "FullControl", "ContainerInherit", "None", "Allow")
            foreach ($keyPath in $Registry) {
                $key = $null
                try {
                    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($keyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [System.Security.AccessControl.RegistryRights]::TakeOwnership)
                    if ($key) { $acl = $key.GetAccessControl()
                        $acl.SetOwner($sid)
                        $key.SetAccessControl($acl)
                    }
                } finally { if ($key) { $key.Close() } }
                try {
                    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($keyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [System.Security.AccessControl.RegistryRights]::ChangePermissions)
                    if ($key) { $acl = $key.GetAccessControl()
                        $acl.SetAccessRule($rule)
                        $key.SetAccessControl($acl)
                        $key.Close()
                        Write-Log -msg "Set ownership for registry: $keyPath"
                    }
                } finally { if ($key) { $key.Close() } }
            }
            return $true
        } catch { Write-Log -msg "Failed to own reg-key: $($_.Exception.Message)"; return $false }
    }
    return $false
}

# Force Remove Function
function Set-OwnAndRemove {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        $FullPath = [System.IO.Path]::GetFullPath($Path)
        if (-not (Test-Path -Path $FullPath)) { return $true }

        # SPEED: Try direct deletion first (fast path for non-protected items)
        try {
            Remove-Item -Path $FullPath -Force -Recurse -ErrorAction Stop
            Write-Log -msg "Removed directly: $FullPath"
            return $true
        } catch {
            Write-Log -msg "Direct removal failed for $FullPath - falling back to ownership+ACL: $($_.Exception.Message)"
        }

        # Slow path: take ownership then delete
        try {
            $ownershipResult = Set-Ownership -Path $Path
            if (-not $ownershipResult) { throw "ACL method failed" }
            Remove-Item -Path $FullPath -Force -Recurse -ErrorAction Stop
            Write-Log -msg "Removed with ACL: $FullPath"
            return $true
        } catch {
            Write-Log -msg "ACL method failed for: $FullPath"
            try {
                $IsFolder = (Get-Item $FullPath -ErrorAction Stop).PSIsContainer
                $CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
                if($IsFolder) { takeown /F "$FullPath" /R /D Y 2>&1 | Write-Log }
                else { takeown /F "$FullPath" /A 2>&1 | Write-Log }
                foreach ($Perm in @("*S-1-5-32-544:F", "System:F", "Administrators:F", "$CurrentUser`:F")) {
                    try {
                        if($IsFolder) { icacls "$FullPath" /grant:R "$Perm" /T /C 2>&1 | Write-Log }
                        else { icacls "$FullPath" /grant:R "$Perm" 2>&1 | Write-Log }
                        if ($LASTEXITCODE -eq 0) { break }
                    } catch { continue }
                }
                Remove-Item -Path $FullPath -Force -Recurse -ErrorAction Stop
                Write-Log -msg "Removed with icacls: $FullPath"
                return $true
            } catch { Write-Log -msg "Failed to remove: $FullPath - $($_.Exception.Message)"; return $false }
        }
    } catch { Write-Log -msg "Error processing path: $Path - $($_.Exception.Message)"; return $false }
}

# ============================================================
# PARALLEL BATCH FILE DELETION — uses runspaces for speed
# ============================================================
function Remove-FilesParallel {
    param([string[]]$Paths, [int]$BatchSize = 8, [string]$Label = "Removing files")

    if ($Paths.Count -eq 0) { return 0 }
    $total = $Paths.Count
    $removed = 0

    # Use runspaces for parallel deletion (PS 5.1 compatible)
    $runspacePool = [RunspaceFactory]::CreateRunspacePool(1, [Math]::Min($BatchSize, 8))
    $runspacePool.Open()
    $tasks = @()

    foreach ($path in $Paths) {
        $ps = [PowerShell]::Create()
        $ps.RunspacePool = $runspacePool
        $null = $ps.AddScript({
            param($p)
            if (Test-Path $p) {
                try { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue; return 1 }
                catch { return 0 }
            }
            return 0
        }).AddArgument($path)
        $tasks += [PSCustomObject]@{ PowerShell = $ps; Handle = $ps.BeginInvoke() }
    }

    $idx = 0
    $writeInterval = [Math]::Max(1, [Math]::Floor($total / 10))
    foreach ($task in $tasks) {
        try {
            $idx++
            $result = $task.PowerShell.EndInvoke($task.Handle)
            $removed += [int]$result[0]
        } finally {
            $task.PowerShell.Dispose()
        }
        if ($idx % $writeInterval -eq 0) {
            $pct = [math]::Floor(($idx / $total) * 100)
            Write-Host ("`r  ${Label}: $idx/$total ($pct%)") -NoNewline
        }
    }
    $runspacePool.Dispose()
    Write-Host ("`r  ${Label}: $removed of $total removed") -ForegroundColor DarkGray
    Write-Log -msg "${Label}: removed $removed of $total entries"
    return $removed
}
