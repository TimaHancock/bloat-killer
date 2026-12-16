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
          PackagedApp               Store/MSIX apps' own startup tasks (current user);
                                    IsEnabled from the task's State, Source is its key;
                                    Name and ExecutablePath from the installed package's
                                    manifest. If the package or manifest can't be read:
                                    the package name, no path; if only the name can't be
                                    resolved: the next name, path kept; a sparse package
                                    (program outside the package): no path. Apps not
                                    installed for this user are left out

        For Run and StartupFolder entries, IsEnabled comes from the matching
        StartupApproved key (the flag Task Manager sets); StartupApprovedPath
        names that key so Phase 4 can write to it; if that key can't be read,
        IsEnabled is $null (unknown). An entry is identified by Source + Name +
        Command: list values (Userinit, Shell, AppInit_DLLs) share one Name. A
        PackagedApp entry is identified by Source alone: its Name is a display
        name, which changes with the display language.

        A location that can't be read is skipped with a Write-Verbose message;
        a missing one is skipped silently. A command value that isn't text can't be run
        by Windows, so it is skipped with a Write-Verbose message. A packaged
        task whose State isn't a DWORD from 0 to 4 is listed with IsEnabled
        $null (unknown), also with a message. Nothing is changed.

    .OUTPUTS
        BloatKiller.StartupItem

    .EXAMPLE
        Get-BkStartup | Where-Object Location -eq 'Run' | Format-Table Name, IsEnabled, ExecutablePath
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.StartupItem')]
    param()

    $hklmCv = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    $hklmCv32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion'
    $hkcuCv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
    $hklmNt = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $hklmNt32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion'
    $hkcuNt = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion'
    $startupSubPath = 'Microsoft\Windows\Start Menu\Programs\Startup'

    # A flag with no disable time: for locations that keep only on/off.
    $newFlag = {
        param([AllowNull()] [object] $IsEnabled)
        [pscustomobject]@{ PSTypeName = 'BloatKiller.StartupFlag'; IsEnabled = $IsEnabled; DisabledAt = $null }
    }
    $flagEnabled = ConvertFrom-BkStartupApprovedValue -Data $null
    $flagUnknown = & $newFlag $null

    # --- Small local helpers -------------------------------------------------
    # StartupApproved value name -> flag. Hashtable keys ignore case, as Windows
    # does for value names. Reads Get-BkRegistryKey directly, not through
    # Read-BkRegistryKey: a missing key gives an empty table (entries enabled),
    # an unreadable one gives $null (entries "unknown", not "enabled").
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
        param([hashtable] $Flags, [string] $Name)
        if ($null -eq $Flags) {
            return $flagUnknown
        }
        $flag = $Flags[$Name]
        if ($null -eq $flag) {
            return $flagEnabled    # no flag means enabled
        }
        $flag
    }

    # A value's text, or $null when it is missing or isn't text.
    $textOf = {
        param([hashtable] $Values, [string] $ValueName, [string] $Source)
        $value = $Values[$ValueName]
        if ($null -ne $value -and $value -isnot [string]) {
            Write-Verbose "Skipped value '$ValueName' in '$Source': not a text value, so Windows can't run it"
            return $null
        }
        $value
    }

    # A plain path (not a command line): no arguments, and quoting doesn't apply.
    $asPath = {
        param([string] $Path)
        [pscustomobject]@{
            PSTypeName     = 'BloatKiller.CommandLine'
            ExecutablePath = ConvertTo-BkExpandedPath -Path $Path
            Arguments      = $null
            IsQuoted       = $null
        }
    }

    # Where = location fields, Parsed = BloatKiller.CommandLine, Flag = BloatKiller.StartupFlag.
    $newItem = {
        param([hashtable] $Where, [string] $Name, [string] $Command, [psobject] $Parsed, [psobject] $Flag)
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
            StartupApprovedPath = $Where.StartupApprovedPath
        }
    }

    # --- 1. Run-style keys: one entry per value ------------------------------
    $runKeys = @(
        @{ Location = 'Run'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmCv\Run"; StartupApprovedPath = "$hklmCv\Explorer\StartupApproved\Run" }
        @{ Location = 'Run'; Scope = 'Machine'; Is32Bit = $true; Source = "$hklmCv32\Run"; StartupApprovedPath = "$hklmCv\Explorer\StartupApproved\Run32" }
        @{ Location = 'Run'; Scope = 'User'; Is32Bit = $false; Source = "$hkcuCv\Run"; StartupApprovedPath = "$hkcuCv\Explorer\StartupApproved\Run" }
        @{ Location = 'RunOnce'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmCv\RunOnce"; StartupApprovedPath = $null }
        @{ Location = 'RunOnce'; Scope = 'Machine'; Is32Bit = $true; Source = "$hklmCv32\RunOnce"; StartupApprovedPath = $null }
        @{ Location = 'RunOnce'; Scope = 'User'; Is32Bit = $false; Source = "$hkcuCv\RunOnce"; StartupApprovedPath = $null }
        @{ Location = 'PolicyRun'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmCv\Policies\Explorer\Run"; StartupApprovedPath = $null }
        @{ Location = 'PolicyRun'; Scope = 'User'; Is32Bit = $false; Source = "$hkcuCv\Policies\Explorer\Run"; StartupApprovedPath = $null }
    )
    foreach ($where in $runKeys) {
        $key = Read-BkRegistryKey -Path $where.Source
        if ($null -eq $key) {
            continue
        }
        $flags = & $readFlags $where.StartupApprovedPath
        foreach ($valueName in @($key.Values.Keys | Sort-Object)) {
            $command = & $textOf $key.Values $valueName $where.Source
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
        @{ Location = 'StartupFolder'; Scope = 'Machine'; Is32Bit = $false; Root = $env:ProgramData; StartupApprovedPath = "$hklmCv\Explorer\StartupApproved\StartupFolder" }
        @{ Location = 'StartupFolder'; Scope = 'User'; Is32Bit = $false; Root = $env:APPDATA; StartupApprovedPath = "$hkcuCv\Explorer\StartupApproved\StartupFolder" }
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

        $flags = & $readFlags $where.StartupApprovedPath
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
                    $arguments = ([string]$shortcut.Arguments).Trim()
                    if (-not $arguments) {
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
                    $parsed = & $asPath $null
                }
            }

            & $newItem $where $file.Name $command $parsed (& $flagFor $flags $file.Name)
        }
    }

    # --- 3. Winlogon Shell and Userinit --------------------------------------
    $winlogonKeys = @(
        @{ Location = 'Winlogon'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmNt\Winlogon"; StartupApprovedPath = $null; ValueNames = @('Shell', 'Userinit') }
        @{ Location = 'Winlogon'; Scope = 'User'; Is32Bit = $false; Source = "$hkcuNt\Winlogon"; StartupApprovedPath = $null; ValueNames = @('Shell') }
    )
    foreach ($where in $winlogonKeys) {
        $key = Read-BkRegistryKey -Path $where.Source
        if ($null -eq $key) {
            continue
        }
        foreach ($valueName in $where.ValueNames) {
            # Both values are comma-separated lists; malware appends to them.
            foreach ($command in ([string](& $textOf $key.Values $valueName $where.Source) -split ',')) {
                if ([string]::IsNullOrWhiteSpace($command)) {
                    continue
                }
                $command = $command.Trim()
                & $newItem $where $valueName $command (Split-BkCommandLine -CommandLine $command) $flagEnabled
            }
        }
    }

    # --- 4. IFEO: programs whose start is redirected to a "Debugger" ---------
    $ifeoRoots = @(
        @{ Location = 'IFEO'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmNt\Image File Execution Options"; StartupApprovedPath = $null }
        @{ Location = 'IFEO'; Scope = 'Machine'; Is32Bit = $true; Source = "$hklmNt32\Image File Execution Options"; StartupApprovedPath = $null }
    )
    foreach ($root in $ifeoRoots) {
        $rootKey = Read-BkRegistryKey -Path $root.Source
        if ($null -eq $rootKey) {
            continue
        }
        foreach ($program in @($rootKey.SubKeyNames | Sort-Object)) {
            $where = $root.Clone()
            $where.Source = "$($root.Source)\$program"
            $key = Read-BkRegistryKey -Path $where.Source
            if ($null -eq $key) {
                continue
            }
            $command = & $textOf $key.Values 'Debugger' $where.Source
            if ([string]::IsNullOrWhiteSpace($command)) {
                continue    # most IFEO keys only hold compatibility settings
            }
            & $newItem $where $program $command (Split-BkCommandLine -CommandLine $command) $flagEnabled
        }
    }

    # --- 5. AppInit_DLLs: loaded into most programs that show a window -------
    $appInitKeys = @(
        @{ Location = 'AppInit'; Scope = 'Machine'; Is32Bit = $false; Source = "$hklmNt\Windows"; StartupApprovedPath = $null }
        @{ Location = 'AppInit'; Scope = 'Machine'; Is32Bit = $true; Source = "$hklmNt32\Windows"; StartupApprovedPath = $null }
    )
    foreach ($where in $appInitKeys) {
        $key = Read-BkRegistryKey -Path $where.Source
        if ($null -eq $key) {
            continue
        }
        $flag = & $newFlag (($key.Values['LoadAppInit_DLLs'] -as [int]) -eq 1)
        # Windows splits this list on spaces or commas (installers use short 8.3 names).
        foreach ($dll in ([string](& $textOf $key.Values 'AppInit_DLLs' $where.Source) -split '[,\s]+')) {
            if ($dll.Length -eq 0) {
                continue
            }
            & $newItem $where 'AppInit_DLLs' $dll (& $asPath $dll) $flag
        }
    }

    # --- 6. Packaged (Store/MSIX) apps that declare a startup task -----------
    # Per user: SystemAppData\<PackageFamilyName>\<TaskId> with a DWORD State
    # (StartupTaskState). Undocumented location, like StartupApproved; it is the
    # state Task Manager shows and sets. Other subkeys have no State.
    $packagedRoot = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    $packagedEnabled = @{ 0 = $false; 1 = $false; 2 = $true; 3 = $false; 4 = $true }    # Disabled, DisabledByUser, Enabled, DisabledByPolicy, EnabledByPolicy
    $packagedWhere = @{ Location = 'PackagedApp'; Scope = 'User'; Is32Bit = $false; Source = $null; StartupApprovedPath = $null }

    # Family -> what the installed package tells us, looked up once per family:
    # $null = not installed (its entries are dropped); otherwise Package and
    # Manifest, either of which is $null when it couldn't be had (logged), and
    # Root, the package folder without a trailing backslash.
    $packageInfoByFamily = @{}
    $packageInfoOf = {
        param([string] $PackageFamily)
        if (-not $packageInfoByFamily.ContainsKey($PackageFamily)) {
            $info = [pscustomobject]@{ Package = $null; Root = $null; Manifest = $null; ManifestPath = $null }
            try {
                $info.Package = Get-BkPackage -FamilyName $PackageFamily
                if ($null -eq $info.Package) {
                    Write-Verbose "Package '$PackageFamily' is not installed for this user; its startup entries are skipped."
                    $info = $null
                }
            } catch {
                Write-Verbose "Could not look up package '$PackageFamily': $($_.Exception.Message)"
            }
            if ($null -ne $info -and $null -ne $info.Package) {
                $info.Root = $info.Package.InstallPath.TrimEnd('\')
                $info.ManifestPath = "$($info.Root)\AppxManifest.xml"
                try {
                    $info.Manifest = Get-BkFileText -Path $info.ManifestPath
                    if ($null -eq $info.Manifest) {
                        Write-Verbose "Manifest not found: '$($info.ManifestPath)'"
                    } elseif ($info.Manifest.Trim().Length -eq 0) {
                        Write-Verbose "Manifest is empty: '$($info.ManifestPath)'"
                        $info.Manifest = $null
                    }
                } catch {
                    Write-Verbose "Could not read manifest '$($info.ManifestPath)': $($_.Exception.Message)"
                }
            }
            $packageInfoByFamily[$PackageFamily] = $info
        }
        $packageInfoByFamily[$PackageFamily]
    }

    # The task's program and display name from the manifest; each step that
    # fails leaves the package name and no path (logged).
    $packagedDetailsOf = {
        param([psobject] $Info, [string] $TaskId, [string] $PackageName)
        $details = [pscustomobject]@{ Name = $PackageName; ExecutablePath = $null }
        if ($null -eq $Info.Manifest) {
            return $details
        }
        try {
            $parsed = ConvertFrom-BkStartupTaskManifest -Manifest $Info.Manifest -TaskId $TaskId -PackageName $PackageName -PackageFullName $Info.Package.FullName
        } catch {
            Write-Verbose "Manifest '$($Info.ManifestPath)' could not be parsed: $($_.Exception.Message)"
            return $details
        }
        if ($null -eq $parsed) {
            Write-Verbose "Startup task '$TaskId' is not declared in manifest '$($Info.ManifestPath)'"
            return $details
        }
        if ($parsed.UsesExternalLocation) {
            # A sparse package: the program sits in the app's own folder, which
            # the package folder doesn't tell us. Better no path than a wrong one.
            Write-Verbose "Startup task '$TaskId' runs from outside its package (external location); program path unknown."
        } elseif ($parsed.Executable) {
            $details.ExecutablePath = "$($Info.Root)\$($parsed.Executable)"
        }
        foreach ($candidate in $parsed.DisplayNames) {
            if (-not $candidate.StartsWith('@{')) {
                $details.Name = $candidate
                break
            }
            try {
                $resolved = Resolve-BkIndirectString -Text $candidate
                $reason = 'Windows could not find it'
            } catch {
                $resolved = $null
                $reason = $_.Exception.Message
            }
            if ($resolved) {
                $details.Name = $resolved
                break
            }
            Write-Verbose "Could not resolve display name '$candidate': $reason"
        }
        $details
    }

    $rootKey = Read-BkRegistryKey -Path $packagedRoot
    $packageFamilies = @()
    if ($null -ne $rootKey) {
        $packageFamilies = @($rootKey.SubKeyNames | Sort-Object)
    }
    foreach ($packageFamily in $packageFamilies) {
        $familyKey = Read-BkRegistryKey -Path "$packagedRoot\$packageFamily"
        if ($null -eq $familyKey) {
            continue
        }
        $packageName = $packageFamily -replace '_[^_]+$', ''    # Name_PublisherId -> Name
        foreach ($taskId in @($familyKey.SubKeyNames | Sort-Object)) {
            $source = "$packagedRoot\$packageFamily\$taskId"
            $taskKey = Read-BkRegistryKey -Path $source
            if ($null -eq $taskKey -or -not $taskKey.Values.ContainsKey('State')) {
                continue
            }
            $info = & $packageInfoOf $packageFamily
            if ($null -eq $info) {
                continue    # not installed: a leftover key that nothing can start
            }
            # A real State is a DWORD (Int32); Int64 is accepted too (test JSON in
            # PowerShell 7). Text, other types or a value outside 0-4 is unknown.
            $state = $taskKey.Values['State']
            $isEnabled = $null
            if (($state -is [int] -or $state -is [long]) -and $state -ge 0 -and $state -le 4) {
                $isEnabled = $packagedEnabled[[int]$state]
            } else {
                Write-Verbose "Unknown startup state '$state' at '$source'; enabled state unknown."
            }
            $where = $packagedWhere.Clone()
            $where.Source = $source
            $details = & $packagedDetailsOf $info $taskId $packageName
            # No command line ($newItem's [string] parameter would turn $null into '').
            $item = & $newItem $where $details.Name $null (& $asPath $details.ExecutablePath) (& $newFlag $isEnabled)
            $item.Command = $null
            $item
        }
    }
}
