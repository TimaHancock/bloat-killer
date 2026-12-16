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
            %VARIABLES% expanded). Command shows Execute and Arguments as
            stored; trust ExecutablePath, not Command.
          - Each COM handler action's DLL is looked up under
            HKLM:\SOFTWARE\Classes\CLSID (once per class ID).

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
    # is missing, the class is the last part of the CIM type name
    # ("...#Root/Microsoft/Windows/TaskScheduler/MSFT_TaskLogonTrigger").
    $classOf = {
        param([psobject] $Item)
        $cimClass = $Item.PSObject.Properties['CimClass']
        if ($null -ne $cimClass -and $null -ne $cimClass.Value -and $cimClass.Value.CimClassName) {
            return [string]$cimClass.Value.CimClassName
        }
        foreach ($typeName in $Item.PSObject.TypeNames) {
            if ($typeName -match '/(MSFT_\w+)$') {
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

    # COM class ID -> DLL path, read once per class ID.
    $dllByClassId = @{}
    $dllOf = {
        param([string] $ClassId)
        if (-not $dllByClassId.ContainsKey($ClassId)) {
            $path = "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\InprocServer32"
            $dll = $null
            try {
                $key = Get-BkRegistryKey -Path $path
                if ($null -ne $key) {
                    $dll = ConvertTo-BkExpandedPath -Path ([string]$key.Values[''])
                }
            } catch {
                Write-Verbose "Could not read registry key '$path': $($_.Exception.Message)"
            }
            $dllByClassId[$ClassId] = $dll
        }
        $dllByClassId[$ClassId]
    }

    # --- One object per task -------------------------------------------------
    foreach ($task in $tasks) {
        $triggers = @(foreach ($trigger in @($task.Triggers | Where-Object { $null -ne $_ })) {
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

        $actions = @(foreach ($action in @($task.Actions | Where-Object { $null -ne $_ })) {
                $class = & $classOf $action
                if ($class -eq 'MSFT_TaskExecAction') {
                    # Execute holds only the program; the arguments are separate.
                    $arguments = & $trimmed $action.Arguments
                    [pscustomobject]@{
                        PSTypeName       = 'BloatKiller.TaskAction'
                        Type             = 'Exec'
                        Command          = & $trimmed ('{0} {1}' -f $action.Execute, $arguments)
                        ExecutablePath   = ConvertTo-BkExpandedPath -Path $action.Execute
                        Arguments        = $arguments
                        WorkingDirectory = & $trimmed $action.WorkingDirectory
                        ClassId          = $null
                    }
                } elseif ($class -eq 'MSFT_TaskComHandlerAction') {
                    $classId = '{' + ([string]$action.ClassId).Trim().Trim('{', '}') + '}'
                    [pscustomobject]@{
                        PSTypeName       = 'BloatKiller.TaskAction'
                        Type             = 'ComHandler'
                        Command          = $classId
                        ExecutablePath   = & $dllOf $classId
                        Arguments        = $null
                        WorkingDirectory = $null
                        ClassId          = $classId
                    }
                } else {
                    # E-mail and message actions (retired by Windows) run nothing.
                    [pscustomobject]@{
                        PSTypeName       = 'BloatKiller.TaskAction'
                        Type             = 'Other'
                        Command          = $class
                        ExecutablePath   = $null
                        Arguments        = $null
                        WorkingDirectory = $null
                        ClassId          = $null
                    }
                }
            })

        $runAs = $null
        $runsElevated = $null
        if ($null -ne $task.Principal) {
            $runAs = $task.Principal.UserId
            if (-not $runAs) {
                $runAs = $task.Principal.GroupId
            }
            $runsElevated = (& $nameOf $runLevelNames $task.Principal.RunLevel) -eq 'Highest'
        }

        $state = & $nameOf $stateNames $task.State

        [pscustomobject]@{
            PSTypeName   = 'BloatKiller.ScheduledTask'
            Name         = $task.TaskName
            Path         = $task.TaskPath
            FullName     = '{0}{1}' -f $task.TaskPath, $task.TaskName
            State        = $state
            IsEnabled    = $state -ne 'Disabled'
            IsHidden     = $null -ne $task.Settings -and [bool]$task.Settings.Hidden
            Author       = $task.Author
            Description  = $task.Description
            RunAs        = $runAs
            RunsElevated = $runsElevated
            Triggers     = $triggers
            Actions      = $actions
        }
    }
}
