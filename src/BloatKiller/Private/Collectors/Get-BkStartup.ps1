function Get-BkStartup {
    <#
    .SYNOPSIS
        Lists everything set to start at boot or sign-in, outside services and tasks (read-only).

    .DESCRIPTION
        Reads these locations (current user and machine):
          Run, RunOnce, PolicyRun   registry values, one entry per value
          StartupFolder             files in the two Startup folders; shortcuts are resolved
          Winlogon                  Shell and Userinit (each comma-separated item is an entry)
          IFEO                      programs with an Image File Execution Options Debugger
          AppInit                   each DLL in AppInit_DLLs (IsEnabled follows
                                    LoadAppInit_DLLs only; Secure Boot also blocks them)

        For Run and StartupFolder entries, IsEnabled comes from the matching
        StartupApproved key (the flag Task Manager sets); StartupApprovedPath
        names that key so Phase 4 can write to it; if that key can't be read,
        IsEnabled is $null (unknown). An entry is identified by Source + Name +
        Command: list values (Userinit, Shell, AppInit_DLLs) share one Name.

        A location that can't be read is skipped with a Write-Verbose message;
        a missing one is skipped silently. Nothing is changed.

    .OUTPUTS
        BloatKiller.StartupItem

    .EXAMPLE
        Get-BkStartup | Where-Object Location -eq 'Run' | Format-Table Name, IsEnabled, ExecutablePath
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.StartupItem')]
    param()

    $machine = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    $machine32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion'
    $user = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
    $machineNt = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $machineNt32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion'
    $userNt = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion'
    $startupSubPath = 'Microsoft\Windows\Start Menu\Programs\Startup'

    $enabled = [pscustomobject]@{ IsEnabled = $true; DisabledAt = $null }
    $unknown = [pscustomobject]@{ IsEnabled = $null; DisabledAt = $null }

    # --- Small local helpers -------------------------------------------------
    $readKey = {
        param([string] $Path)
        try {
            Get-BkRegistryKey -Path $Path
        } catch {
            Write-Verbose "Could not read registry key '$Path': $($_.Exception.Message)"
        }
    }

    # StartupApproved value name -> { IsEnabled; DisabledAt }. Hashtable keys
    # ignore case, as Windows does for value names. Returns $null when the key
    # exists but can't be read, so entries become "unknown", not "enabled".
    $readFlags = {
        param([string] $Path)
        $flags = @{}
        if ($Path) {
            try {
                $key = Get-BkRegistryKey -Path $Path
            } catch {
                Write-Verbose "Could not read registry key '$Path' (enabled state unknown): $($_.Exception.Message)"
                return $null
            }
            if ($null -ne $key) {
                foreach ($name in @($key.Values.Keys)) {
                    $flags[$name] = ConvertFrom-BkStartupApprovedValue -Data ($key.Values[$name] -as [byte[]])
                }
            }
        }
        $flags
    }

    $flagFor = {
        param($Flags, [string] $Name)
        if ($null -eq $Flags) {
            return $unknown
        }
        $flag = $Flags[$Name]
        if ($null -eq $flag) {
            return $enabled    # no flag means enabled
        }
        $flag
    }

    # Where = location fields, Parsed = { ExecutablePath; Arguments; IsQuoted },
    # Flag = { IsEnabled; DisabledAt }.
    $newItem = {
        param([hashtable] $Where, [string] $Name, [string] $Command, $Parsed, $Flag)
        [pscustomobject]@{
            PSTypeName          = 'BloatKiller.StartupItem'
            Name                = $Name
            Location            = $Where.Location
            Scope               = $Where.Scope
            Is32Bit             = $Where.Is32Bit
            Source              = $Where.Source
            Command             = $Command
            ExecutablePath      = $Parsed.ExecutablePath
            Arguments           = $Parsed.Arguments
            IsQuoted            = $Parsed.IsQuoted
            IsEnabled           = $Flag.IsEnabled
            DisabledAt          = $Flag.DisabledAt
            StartupApprovedPath = $Where.Approved
        }
    }

    # A plain path (not a command line): no arguments, and quoting doesn't apply.
    $asPath = {
        param([string] $Path)
        [pscustomobject]@{ ExecutablePath = ConvertTo-BkExpandedPath -Path $Path; Arguments = $null; IsQuoted = $null }
    }

    # --- 1. Run-style keys: one entry per value ------------------------------
    $runKeys = @(
        @{ Location = 'Run'; Scope = 'Machine'; Is32Bit = $false; Source = "$machine\Run"; Approved = "$machine\Explorer\StartupApproved\Run" }
        @{ Location = 'Run'; Scope = 'Machine'; Is32Bit = $true; Source = "$machine32\Run"; Approved = "$machine\Explorer\StartupApproved\Run32" }
        @{ Location = 'Run'; Scope = 'User'; Is32Bit = $false; Source = "$user\Run"; Approved = "$user\Explorer\StartupApproved\Run" }
        @{ Location = 'RunOnce'; Scope = 'Machine'; Is32Bit = $false; Source = "$machine\RunOnce"; Approved = $null }
        @{ Location = 'RunOnce'; Scope = 'Machine'; Is32Bit = $true; Source = "$machine32\RunOnce"; Approved = $null }
        @{ Location = 'RunOnce'; Scope = 'User'; Is32Bit = $false; Source = "$user\RunOnce"; Approved = $null }
        @{ Location = 'PolicyRun'; Scope = 'Machine'; Is32Bit = $false; Source = "$machine\Policies\Explorer\Run"; Approved = $null }
        @{ Location = 'PolicyRun'; Scope = 'User'; Is32Bit = $false; Source = "$user\Policies\Explorer\Run"; Approved = $null }
    )
    foreach ($where in $runKeys) {
        $key = & $readKey $where.Source
        if ($null -eq $key) {
            continue
        }
        $flags = & $readFlags $where.Approved
        foreach ($valueName in @($key.Values.Keys | Sort-Object)) {
            $command = $key.Values[$valueName]
            if ($command -isnot [string]) {
                Write-Verbose "Skipped value '$valueName' in '$($where.Source)': not a text value, so Windows can't run it"
                continue
            }
            if ([string]::IsNullOrWhiteSpace($command)) {
                continue    # runs nothing
            }
            $name = $valueName
            if ($name -eq '') {
                $name = '(Default)'
            }
            & $newItem $where $name $command (Split-BkCommandLine -CommandLine $command) (& $flagFor $flags $valueName)
        }
    }

    # --- 2. Startup folders: one entry per file -------------------------------
    $folders = @(
        @{ Location = 'StartupFolder'; Scope = 'Machine'; Is32Bit = $false; Root = $env:ProgramData; Approved = "$machine\Explorer\StartupApproved\StartupFolder" }
        @{ Location = 'StartupFolder'; Scope = 'User'; Is32Bit = $false; Root = $env:APPDATA; Approved = "$user\Explorer\StartupApproved\StartupFolder" }
    )
    foreach ($where in $folders) {
        if ([string]::IsNullOrWhiteSpace($where.Root)) {
            continue
        }
        $where.Source = Join-Path -Path $where.Root -ChildPath $startupSubPath
        try {
            $files = @(Get-BkFolderFile -Path $where.Source)
        } catch {
            Write-Verbose "Could not list folder '$($where.Source)': $($_.Exception.Message)"
            continue
        }
        if ($files.Count -eq 0) {
            continue
        }

        $flags = & $readFlags $where.Approved
        $shortcutFailureLogged = $false
        foreach ($file in @($files | Sort-Object -Property Name)) {
            if ($file.Name -eq 'desktop.ini') {
                continue    # Windows' own file that names the folder
            }
            # Any file other than a shortcut runs as itself.
            $command = $file.FullName
            $parsed = & $asPath $file.FullName

            if ($file.Name -like '*.lnk') {
                try {
                    $shortcut = Get-BkShortcut -Path $file.FullName
                    $arguments = [string]$shortcut.Arguments
                    $arguments = $arguments.Trim()
                    if ($arguments.Length -eq 0) {
                        $arguments = $null
                    }
                    $parsed = & $asPath $shortcut.TargetPath
                    $parsed.Arguments = $arguments
                    if ($null -ne $parsed.ExecutablePath) {
                        $command = ('"{0}" {1}' -f $shortcut.TargetPath, $arguments).Trim()
                    }
                } catch {
                    # If Windows Script Host is blocked every shortcut fails, so log once per folder.
                    if (-not $shortcutFailureLogged) {
                        Write-Verbose "Could not read shortcut '$($file.FullName)' (later failures in this folder are not logged): $($_.Exception.Message)"
                        $shortcutFailureLogged = $true
                    }
                    $parsed = [pscustomobject]@{ ExecutablePath = $null; Arguments = $null; IsQuoted = $null }
                }
            }

            & $newItem $where $file.Name $command $parsed (& $flagFor $flags $file.Name)
        }
    }

    # --- 3. Winlogon Shell and Userinit --------------------------------------
    $winlogonKeys = @(
        @{ Location = 'Winlogon'; Scope = 'Machine'; Is32Bit = $false; Source = "$machineNt\Winlogon"; Approved = $null; ValueNames = @('Shell', 'Userinit') }
        @{ Location = 'Winlogon'; Scope = 'User'; Is32Bit = $false; Source = "$userNt\Winlogon"; Approved = $null; ValueNames = @('Shell') }
    )
    foreach ($where in $winlogonKeys) {
        $key = & $readKey $where.Source
        if ($null -eq $key) {
            continue
        }
        foreach ($valueName in $where.ValueNames) {
            # Both values are comma-separated lists; malware appends to them.
            foreach ($command in ([string]$key.Values[$valueName] -split ',')) {
                if ([string]::IsNullOrWhiteSpace($command)) {
                    continue
                }
                $command = $command.Trim()
                & $newItem $where $valueName $command (Split-BkCommandLine -CommandLine $command) $enabled
            }
        }
    }

    # --- 4. IFEO: programs whose start is redirected to a "Debugger" ---------
    $ifeoRoots = @(
        @{ Location = 'IFEO'; Scope = 'Machine'; Is32Bit = $false; Source = "$machineNt\Image File Execution Options"; Approved = $null }
        @{ Location = 'IFEO'; Scope = 'Machine'; Is32Bit = $true; Source = "$machineNt32\Image File Execution Options"; Approved = $null }
    )
    foreach ($root in $ifeoRoots) {
        $rootKey = & $readKey $root.Source
        if ($null -eq $rootKey) {
            continue
        }
        foreach ($program in @($rootKey.SubKeyNames | Sort-Object)) {
            $where = $root.Clone()
            $where.Source = "$($root.Source)\$program"
            $key = & $readKey $where.Source
            if ($null -eq $key) {
                continue
            }
            $command = [string]$key.Values['Debugger']
            if ([string]::IsNullOrWhiteSpace($command)) {
                continue    # most IFEO keys only hold compatibility settings
            }
            & $newItem $where $program $command (Split-BkCommandLine -CommandLine $command) $enabled
        }
    }

    # --- 5. AppInit_DLLs: loaded into most programs that show a window -------
    $appInitKeys = @(
        @{ Location = 'AppInit'; Scope = 'Machine'; Is32Bit = $false; Source = "$machineNt\Windows"; Approved = $null }
        @{ Location = 'AppInit'; Scope = 'Machine'; Is32Bit = $true; Source = "$machineNt32\Windows"; Approved = $null }
    )
    foreach ($where in $appInitKeys) {
        $key = & $readKey $where.Source
        if ($null -eq $key) {
            continue
        }
        $flag = [pscustomobject]@{ IsEnabled = (($key.Values['LoadAppInit_DLLs'] -as [int]) -eq 1); DisabledAt = $null }
        # Windows splits this list on spaces or commas (installers use short 8.3 names).
        foreach ($dll in ([string]$key.Values['AppInit_DLLs'] -split '[,\s]+')) {
            if ($dll.Length -eq 0) {
                continue
            }
            & $newItem $where 'AppInit_DLLs' $dll (& $asPath $dll) $flag
        }
    }
}
