function Get-BkService {
    <#
    .SYNOPSIS
        Takes a read-only snapshot of every Windows service: start type, account, real binary and dependencies.

    .DESCRIPTION
        Combines one Win32_Service query with a read of each service's registry
        key, to add what services.msc shows but CIM does not reliably expose:
          - "Automatic (Delayed Start)"  (DelayedAutostart = 1, only for Auto services)
          - "(Trigger Start)"            (a TriggerInfo subkey exists)
          - dependencies                 (DependOnService, plus members of any DependOnGroup
                                          load-order group, and the reverse: DependentServices)
          - per-user service instances   (registry Type has the 0x80 instance bit)
          - the DLL running inside a shared svchost.exe (Parameters\ServiceDll,
            or ServiceDll on the service key itself for older services)

        A registry key that is missing or unreadable affects only that service:
        its registry-based fields stay empty. An unreadable key is reported
        with Write-Verbose.

        Kernel drivers (Win32_SystemDriver) are deliberately not collected.
        This function only reads. It never starts, stops or reconfigures anything.

    .OUTPUTS
        BloatKiller.Service

    .EXAMPLE
        Get-BkService | Where-Object StartType -eq 'AutomaticDelayed' | Select-Object DisplayName

    .EXAMPLE
        Get-BkService | Where-Object IsSharedProcess | Group-Object SvchostGroup

        Which services share each svchost.exe group.
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Service')]
    param()

    $properties = @(
        'Name', 'DisplayName', 'Description', 'State', 'StartMode',
        'PathName', 'ProcessId', 'StartName', 'AcceptStop'
    )
    try {
        $services = @(Get-BkCimInstance -ClassName 'Win32_Service' -Property $properties)
    } catch {
        throw "Could not query Win32_Service: $($_.Exception.Message)"
    }

    $servicesRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services'

    # CIM StartMode -> the wording services.msc uses. Hashtable keys ignore case.
    $startTypes = @{
        Auto     = 'Automatic'
        Manual   = 'Manual'
        Disabled = 'Disabled'
        Boot     = 'Boot'
        System   = 'System'
    }

    # Registry 'Type' bit Windows sets on per-user service instances (winsvc.h).
    $serviceUserServiceInstance = 0x80

    # Load-order groups, filled while building records (step 2 resolves them).
    $groupOf = @{}
    $requiredGroupsOf = @{}

    # --- 1. One record per service ------------------------------------------
    $records = foreach ($service in $services) {
        $name = [string]$service.Name
        $command = Split-BkCommandLine -CommandLine $service.PathName

        # A text match, not Split-Path: it cannot throw on an odd path.
        $isShared = [string]$command.ExecutablePath -match '(^|\\)svchost\.exe$'
        $svchostGroup = $null
        if ($isShared -and $command.Arguments -match '(?:^|\s)-k\s+(\S+)') {
            $svchostGroup = $Matches[1]
        }

        # Registry: a failure here must not stop the whole scan.
        $key = $null
        $parametersKey = $null
        try {
            $key = Get-BkRegistryKey -Path "$servicesRoot\$name"
            if ($isShared) {
                $parametersKey = Get-BkRegistryKey -Path "$servicesRoot\$name\Parameters"
            }
        } catch {
            Write-Verbose "Could not read the registry key for service '$name': $($_.Exception.Message)"
        }
        $values = @{}
        if ($null -ne $key) {
            $values = $key.Values
        }

        $startType = $startTypes[[string]$service.StartMode]
        if ($null -eq $startType) {
            $startType = [string]$service.StartMode
        }
        if ($startType -eq 'Automatic' -and $values['DelayedAutostart'] -eq 1) {
            $startType = 'AutomaticDelayed'
        }

        $serviceDll = $null
        if ($isShared) {
            $rawDll = $values['ServiceDll']
            if ($null -ne $parametersKey -and $parametersKey.Values['ServiceDll']) {
                $rawDll = $parametersKey.Values['ServiceDll']
            }
            # A plain path, not a command line: normalise it without splitting on spaces.
            $serviceDll = ConvertTo-BkExpandedPath -Path $rawDll
        }

        $isPerUser = $null -ne $values['Type'] -and ([int64]$values['Type'] -band $serviceUserServiceInstance) -ne 0

        if ($values['Group']) {
            $groupOf[$name] = [string]$values['Group']
        }
        $requiredGroupsOf[$name] = @($values['DependOnGroup'] | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

        $processId = $null
        if ([int]$service.ProcessId -gt 0) {
            $processId = [int]$service.ProcessId
        }

        [pscustomobject]@{
            PSTypeName        = 'BloatKiller.Service'
            Name              = $name
            DisplayName       = $service.DisplayName
            Description       = $service.Description
            State             = $service.State
            StartType         = $startType
            HasTriggers       = $null -ne $key -and @($key.SubKeyNames) -contains 'TriggerInfo'
            Account           = $service.StartName
            ProcessId         = $processId
            BinaryPath        = $service.PathName
            ExecutablePath    = $command.ExecutablePath
            Arguments         = $command.Arguments
            IsSharedProcess   = $isShared
            SvchostGroup      = $svchostGroup
            ServiceDll        = $serviceDll
            IsPerUserService  = $isPerUser
            CanStop           = [bool]$service.AcceptStop
            RequiredServices  = [string[]]@($values['DependOnService'] | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            DependentServices = [string[]]@()
        }
    }

    # --- 2. A dependency on a load-order group means one on each member ----
    $membersOf = @{}
    foreach ($serviceName in $groupOf.Keys) {
        $group = $groupOf[$serviceName]
        if (-not $membersOf.ContainsKey($group)) {
            $membersOf[$group] = New-Object -TypeName 'System.Collections.Generic.List[string]'
        }
        $membersOf[$group].Add($serviceName)
    }
    foreach ($record in $records) {
        $viaGroups = @(foreach ($group in $requiredGroupsOf[$record.Name]) {
                if ($membersOf.ContainsKey($group)) {
                    $membersOf[$group] | Where-Object { $_ -ne $record.Name }
                }
            })
        if ($viaGroups.Count -gt 0) {
            # Service names ignore case (the registry and CIM may differ), and
            # Select-Object -Unique does not, so drop repeats with a set.
            $seen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
            $record.RequiredServices = [string[]]@($record.RequiredServices + $viaGroups | Where-Object { $seen.Add($_) })
        }
    }

    # --- 3. Reverse the dependencies once (hashtable, not a search per service)
    $dependents = @{}
    foreach ($record in $records) {
        foreach ($required in $record.RequiredServices) {
            if (-not $dependents.ContainsKey($required)) {
                $dependents[$required] = New-Object -TypeName 'System.Collections.Generic.List[string]'
            }
            $dependents[$required].Add($record.Name)
        }
    }

    foreach ($record in $records) {
        if ($dependents.ContainsKey($record.Name)) {
            $record.DependentServices = [string[]]$dependents[$record.Name].ToArray()
        }
        $record
    }
}
