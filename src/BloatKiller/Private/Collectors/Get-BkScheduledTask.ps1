function Get-BkScheduledTask {
    <#
    .SYNOPSIS
        Lists every scheduled task: state, account, triggers and what it runs (read-only).

    .DESCRIPTION
        One CIM query (MSFT_ScheduledTask, the data behind Get-ScheduledTask),
        then per task:
          - State and RunLevel numbers become names (State 1 = Disabled, ...).
          - Each trigger's kind comes from its CIM class name
            (MSFT_TaskLogonTrigger -> AtLogon); a repetition such as PT1H
            becomes a [timespan].
          - Each Exec action's program is normalised (quotes removed,
            %VARIABLES% expanded). Per-user variables (%LOCALAPPDATA% and so
            on) are expanded only for tasks that run as the current user;
            otherwise they would point into the wrong profile, so they are
            left as written. A bare name such as powershell.exe stays bare.
            Command shows Execute and Arguments as stored; trust
            ExecutablePath, not Command.
          - Each COM handler action's server is looked up under
            HKLM:\SOFTWARE\Classes\CLSID (InprocServer32, else
            LocalServer32), once per class ID.

        A task whose data can't be read is skipped with a Write-Verbose
        message naming it, so one damaged task doesn't stop the scan.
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

    try {
        $tasks = @(Get-BkCimInstance -ClassName 'MSFT_ScheduledTask' -Namespace 'Root/Microsoft/Windows/TaskScheduler')
    } catch {
        throw "Could not query scheduled tasks: $($_.Exception.Message)"
    }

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

    # A nested CIM object's class name. Real CIM objects carry CimClass; if it
    # is missing, the class is the last part of the CIM type name, with or
    # without a namespace ("...#Root/.../TaskScheduler/MSFT_TaskLogonTrigger"
    # or "...#MSFT_TaskLogonTrigger").
    $classOf = {
        param([psobject] $Item)
        $cimClass = $Item.PSObject.Properties['CimClass']
        if ($null -ne $cimClass -and $null -ne $cimClass.Value -and $cimClass.Value.CimClassName) {
            return [string]$cimClass.Value.CimClassName
        }
        foreach ($typeName in $Item.PSObject.TypeNames) {
            if ($typeName -match '[#/](MSFT_\w+)$') {
                return $Matches[1]
            }
        }
        $null
    }

    # Text with surrounding spaces removed, or $null when empty.
    $trimmed = {
        param([string] $Text)
        $Text = $Text.Trim()
        if ($Text.Length -eq 0) {
            return $null
        }
        $Text
    }

    # An Exec action's program. Per-user variables are expanded only when the
    # task runs as the current user (RunAs may be "DOMAIN\name" or "name").
    $programPathOf = {
        param([string] $Execute, [string] $RunAs)
        $runsAsMe = $RunAs -and ($RunAs -split '\\')[-1] -eq $env:USERNAME
        if (-not $runsAsMe -and $Execute -match $perUserVariable) {
            return & $trimmed $Execute.Trim().Trim('"')
        }
        ConvertTo-BkExpandedPath -Path $Execute
    }

    # COM class ID -> the file that serves it, read once per class ID.
    # InprocServer32 holds a DLL path; LocalServer32 a command line (an .exe).
    $serverByClassId = @{}
    $serverOf = {
        param([string] $ClassId)
        if (-not $serverByClassId.ContainsKey($ClassId)) {
            $server = $null
            foreach ($kind in 'InprocServer32', 'LocalServer32') {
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
                    break
                }
            }
            $serverByClassId[$ClassId] = $server
        }
        $serverByClassId[$ClassId]
    }

    $newAction = {
        param([string] $Type, [string] $Command, [string] $ExecutablePath, [string] $Arguments, [string] $WorkingDirectory, [string] $ClassId)
        [pscustomobject]@{
            PSTypeName       = 'BloatKiller.TaskAction'
            Type             = $Type
            Command          = & $trimmed $Command
            ExecutablePath   = & $trimmed $ExecutablePath
            Arguments        = & $trimmed $Arguments
            WorkingDirectory = & $trimmed $WorkingDirectory
            ClassId          = & $trimmed $ClassId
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
                        $repeatEvery = $null    # not an ISO 8601 duration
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
                    $arguments = & $trimmed $action.Arguments
                    & $newAction 'Exec' ('{0} {1}' -f $action.Execute, $arguments) (& $programPathOf $action.Execute $runAs) $arguments $action.WorkingDirectory $null
                } elseif ($class -eq 'MSFT_TaskComHandlerAction') {
                    $bareId = ([string]$action.ClassId).Trim().Trim('{', '}')
                    if ($bareId.Length -eq 0) {
                        & $newAction 'ComHandler' $null $null $null $null $null    # damaged action
                    } else {
                        $classId = '{' + $bareId + '}'
                        & $newAction 'ComHandler' $classId (& $serverOf $classId) $null $null $classId
                    }
                } else {
                    # E-mail and message actions (retired by Windows) run nothing.
                    & $newAction 'Other' $class $null $null $null $null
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
}
