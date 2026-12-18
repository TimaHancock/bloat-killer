function Get-BkScheduledTask {
    <#
    .SYNOPSIS
        Lists every scheduled task: state, account, triggers and what it runs (read-only).

    .DESCRIPTION
        One CIM query (MSFT_ScheduledTask, the data behind Get-ScheduledTask),
        then per task:
          - State and RunLevel numbers become names (State 1 = Disabled, ...).
          - Each trigger's kind comes from its CIM class name,
            read from CimSystemProperties.ClassName rather than the slow
            CimClass (MSFT_TaskLogonTrigger -> AtLogon); a repetition such as PT1H
            becomes a [timespan].
          - Each Exec action's program is normalised (quotes removed,
            %VARIABLES% expanded). Per-user variables (%LOCALAPPDATA% and so
            on) are expanded only for tasks that run as the current user
            (same domain and name); otherwise they would point into the wrong
            profile, so they are left as written while the rest is expanded. A bare name such as powershell.exe stays bare.
            Command shows Execute and Arguments as stored; trust
            ExecutablePath, not Command.
          - Each COM handler action's server is looked up under
            HKLM:\SOFTWARE\Classes\CLSID (InprocServer32, else
            LocalServer32), once per class ID.

        A task whose data can't be read is skipped with a Write-Verbose
        message naming it, so one damaged task doesn't stop the scan.
        -Verbose also shows how long the Windows query took and how long
        reading the tasks took, to tell which part of a slow scan to fix.
        Without elevation Windows returns only the tasks this user may see.
        Nothing is changed.

    .OUTPUTS
        BloatKiller.ScheduledTask

    .EXAMPLE
        Get-BkScheduledTask | Where-Object { $_.Triggers.Type -contains 'AtLogon' } | Select-Object FullName, RunAs
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.ScheduledTask')]
    param()

    $stateNames = @{ 0 = 'Unknown'; 1 = 'Disabled'; 2 = 'Queued'; 3 = 'Ready'; 4 = 'Running' }
    $runLevelNames = @{ 0 = 'Limited'; 1 = 'Highest' }
    $triggerTypes = @{
        MSFT_TaskLogonTrigger              = 'AtLogon'
        MSFT_TaskBootTrigger               = 'AtStartup'
        MSFT_TaskDailyTrigger              = 'Daily'
        MSFT_TaskWeeklyTrigger             = 'Weekly'
        MSFT_TaskTimeTrigger               = 'Once'
        MSFT_TaskEventTrigger              = 'OnEvent'
        MSFT_TaskIdleTrigger               = 'OnIdle'
        MSFT_TaskSessionStateChangeTrigger = 'OnSessionChange'
        MSFT_TaskRegistrationTrigger       = 'OnRegistration'
    }
    # Variables that resolve against the scanning user's profile.
    $perUserVariable = '%(USERPROFILE|LOCALAPPDATA|APPDATA|TEMP|TMP|HOMEDRIVE|HOMEPATH|USERNAME|ONEDRIVE)%'

    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $tasks = @(Get-BkCimInstance -ClassName 'MSFT_ScheduledTask' -Namespace 'Root/Microsoft/Windows/TaskScheduler')
    } catch {
        throw "Could not query scheduled tasks: $($_.Exception.Message)"
    }
    $querySeconds = $watch.Elapsed.TotalSeconds

    # --- Small local helpers -------------------------------------------------

    # CIM numbers become names; a value that is already a name passes through.
    $nameOf = {
        param([hashtable] $Names, $Value)
        if ($null -eq $Value) {
            return $null
        }
        $number = $Value -as [int]
        if ($null -ne $number -and $Names.ContainsKey($number)) {
            return $Names[$number]
        }
        [string]$Value
    }

    # A nested CIM object's class name. Real CIM objects carry it in
    # CimSystemProperties.ClassName, a plain field read locally. CimClass is
    # deliberately not read: on a real object it builds the whole class
    # description (and may ask Windows for it), which made reading hundreds of
    # tasks slow. If the field is missing or empty, the class is the last part
    # of the CIM type name, with or without a namespace
    # ("...#Root/.../TaskScheduler/MSFT_TaskLogonTrigger" or
    # "...#MSFT_TaskLogonTrigger").
    $classOf = {
        param([psobject] $Item)
        $system = $Item.PSObject.Properties['CimSystemProperties']
        if ($null -ne $system -and $null -ne $system.Value -and $system.Value.ClassName) {
            return [string]$system.Value.ClassName
        }
        foreach ($typeName in $Item.PSObject.TypeNames) {
            if ($typeName -match '[#/](MSFT_\w+)$') {
                return $Matches[1]
            }
        }
        $null
    }


    # An Exec action's program. Per-user variables are expanded only when the
    # task runs as the current user: "DOMAIN\name" must match both parts,
    # a bare "name" matches the name.
    $programPathOf = {
        param([string] $Execute, [string] $RunAs)
        $parts = $RunAs -split '\\'
        $runsAsMe = $RunAs -and $parts[-1] -eq $env:USERNAME -and ($parts.Count -eq 1 -or $parts[0] -eq $env:USERDOMAIN)
        if ($runsAsMe) {
            return ConvertTo-BkExpandedPath -Path $Execute
        }
        # Hide the per-user variables while the rest is normalised, then put
        # them back as written. '|' can't appear in a Windows path.
        $masked = [regex]::Replace($Execute, $perUserVariable, '|$1|', 'IgnoreCase')
        $path = ConvertTo-BkExpandedPath -Path $masked
        if ($null -eq $path) {
            return $null
        }
        [regex]::Replace($path, '\|(\w+)\|', '%$1%')
    }

    # COM class ID -> the file that serves it, read once per class ID.
    # InprocServer32 holds a DLL path; LocalServer32 a command line (an .exe).
    $serverByClassId = @{}
    $serverOf = {
        param([string] $ClassId)
        if (-not $serverByClassId.ContainsKey($ClassId)) {
            $server = $null
            foreach ($kind in 'InprocServer32', 'LocalServer32') {
                # Get-BkRegistryKey directly, not Read-BkRegistryKey: a missing
                # InprocServer32 falls through to LocalServer32, but an unreadable
                # one must stop the lookup. The DLL is normally what runs, so the
                # .exe would be the wrong file; better unknown than wrong.
                $path = "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\$kind"
                try {
                    $key = Get-BkRegistryKey -Path $path
                } catch {
                    Write-Verbose "Could not read registry key '$path': $($_.Exception.Message)"
                    break
                }
                if ($null -ne $key) {
                    $value = [string]$key.Values['']
                    if ($kind -eq 'InprocServer32') {
                        $server = ConvertTo-BkExpandedPath -Path $value
                    } else {
                        $server = (Split-BkCommandLine -CommandLine $value).ExecutablePath
                    }
                    if ($null -ne $server) {
                        break    # an empty InprocServer32 falls through to LocalServer32
                    }
                }
            }
            $serverByClassId[$ClassId] = $server
        }
        $serverByClassId[$ClassId]
    }

    # Fields left out of the hashtable come out as $null (index access, because
    # strict mode throws on a missing key read with a dot).
    $newAction = {
        param([hashtable] $Fields)
        [pscustomobject]@{
            PSTypeName       = 'BloatKiller.TaskAction'
            Type             = $Fields['Type']
            Command          = ConvertTo-BkTextOrNull $Fields['Command']
            ExecutablePath   = $Fields['ExecutablePath']
            Arguments        = ConvertTo-BkTextOrNull $Fields['Arguments']
            WorkingDirectory = ConvertTo-BkTextOrNull $Fields['WorkingDirectory']
            ClassId          = $Fields['ClassId']
        }
    }

    # --- One task -> one BloatKiller.ScheduledTask ---------------------------
    $convertTask = {
        param([psobject] $Task)

        $runAs = $null
        $runsElevated = $null
        if ($null -ne $Task.Principal) {
            $runAs = $Task.Principal.UserId
            if (-not $runAs) {
                $runAs = $Task.Principal.GroupId
            }
            $runsElevated = (& $nameOf $runLevelNames $Task.Principal.RunLevel) -eq 'Highest'
        }

        $triggers = @(foreach ($trigger in @($Task.Triggers | Where-Object { $null -ne $_ })) {
                $type = $triggerTypes[[string](& $classOf $trigger)]
                if ($null -eq $type) {
                    $type = 'Other'    # e.g. monthly triggers, shown by CIM as the base class
                }
                $repeatEvery = $null
                if ($null -ne $trigger.Repetition -and $trigger.Repetition.Interval) {
                    try {
                        $repeatEvery = [System.Xml.XmlConvert]::ToTimeSpan([string]$trigger.Repetition.Interval)
                    } catch {
                        Write-Verbose "Ignored repetition interval '$($trigger.Repetition.Interval)' on task '$($Task.TaskPath)$($Task.TaskName)': not an ISO 8601 duration"
                    }
                }
                [pscustomobject]@{
                    PSTypeName  = 'BloatKiller.TaskTrigger'
                    Type        = $type
                    Enabled     = $null -eq $trigger.Enabled -or [bool]$trigger.Enabled
                    RepeatEvery = $repeatEvery
                }
            })

        $actions = @(foreach ($action in @($Task.Actions | Where-Object { $null -ne $_ })) {
                $class = & $classOf $action
                if ($class -eq 'MSFT_TaskExecAction') {
                    # Execute holds only the program; the arguments are separate.
                    $arguments = ConvertTo-BkTextOrNull $action.Arguments
                    & $newAction @{
                        Type             = 'Exec'
                        Command          = '{0} {1}' -f $action.Execute, $arguments
                        ExecutablePath   = & $programPathOf $action.Execute $runAs
                        Arguments        = $arguments
                        WorkingDirectory = $action.WorkingDirectory
                    }
                } elseif ($class -eq 'MSFT_TaskComHandlerAction') {
                    $bareId = ([string]$action.ClassId).Trim().Trim('{', '}')
                    if ($bareId.Length -eq 0) {
                        & $newAction @{ Type = 'ComHandler' }    # damaged action
                    } else {
                        $classId = '{' + $bareId + '}'
                        & $newAction @{ Type = 'ComHandler'; Command = $classId; ExecutablePath = & $serverOf $classId; ClassId = $classId }
                    }
                } else {
                    # E-mail and message actions (retired by Windows) run nothing;
                    # Command names the CIM class so the report can say what it is.
                    & $newAction @{ Type = 'Other'; Command = $class }
                }
            })

        $state = & $nameOf $stateNames $Task.State

        [pscustomobject]@{
            PSTypeName   = 'BloatKiller.ScheduledTask'
            Name         = $Task.TaskName
            Path         = $Task.TaskPath
            FullName     = '{0}{1}' -f $Task.TaskPath, $Task.TaskName
            State        = $state
            IsEnabled    = $state -ne 'Disabled'
            IsHidden     = $null -ne $Task.Settings -and [bool]$Task.Settings.Hidden
            Author       = $Task.Author
            Description  = $Task.Description
            RunAs        = $runAs
            RunsElevated = $runsElevated
            Triggers     = $triggers
            Actions      = $actions
        }
    }

    foreach ($task in $tasks) {
        try {
            & $convertTask $task
        } catch {
            Write-Verbose "Skipped task '$($task.TaskPath)$($task.TaskName)': $($_.Exception.Message)"
        }
    }
    Write-Verbose ('Scheduled tasks: the Windows query took {0:N1} s; reading {1} tasks took {2:N1} s' -f $querySeconds, $tasks.Count, ($watch.Elapsed.TotalSeconds - $querySeconds))
}
