function Get-BkScheduledTaskRunInfo {
    <#
    .SYNOPSIS
        Tells when one scheduled task last ran, what that run returned, and when it runs next (read-only).

    .DESCRIPTION
        Adapter around Get-ScheduledTaskInfo (module ScheduledTasks) for one
        task. The scan leaves this out: one query per task would slow it.

        Contract:
          - BloatKiller.TaskRunInfo { LastRunTime; LastResult; LastResultHex;
            LastResultMeaning; NextRunTime; MissedRuns }.
          - Never run: LastRunTime $null (Windows reports a date in 1999, or
            none). No next run (no time trigger, or disabled): NextRunTime $null
            (Windows gives none).
          - LastResult is the number Windows keeps (unsigned, so as a 64-bit
            number); LastResultHex the same as 0x00041303; LastResultMeaning
            plain words for the common codes, else $null.
          - Task gone (the cmdlet's own "not found" error, Test-BkNotFoundError)
            -> $null. Any other error -> thrown.

    .PARAMETER TaskPath
        The task's folder, as the scan reports it (Path, for example \FakeVendor\).

    .PARAMETER TaskName
        The task's name (Name).

    .OUTPUTS
        BloatKiller.TaskRunInfo, or $null.

    .EXAMPLE
        Get-BkScheduledTaskRunInfo -TaskPath '\FakeVendor\' -TaskName 'FakeUpdate'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.TaskRunInfo')]
    param(
        [Parameter(Mandatory = $true)]
        [string] $TaskPath,

        [Parameter(Mandatory = $true)]
        [string] $TaskName
    )

    # Task Scheduler result codes (https://learn.microsoft.com/windows/win32/taskschd/task-scheduler-error-and-success-constants).
    # The L makes each a 64-bit number: 0x8004131F alone would be read as a negative int.
    $meanings = @{
        0x00000000L = 'Completed successfully'
        0x00041300L = 'Ready to run'
        0x00041301L = 'Running now'
        0x00041303L = 'Has not run yet'
        0x00041306L = 'Stopped by a user or by Windows'
        0x8004131FL = 'Not started: an earlier run was still going'
    }
    # A last run before this means "never" (Windows uses 30 Nov 1999).
    $never = [datetime]'2000-01-01'

    try {
        $info = Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop
    } catch {
        if (Test-BkNotFoundError -ErrorRecord $_) {
            return $null
        }
        throw
    }

    $result = [long][uint32]$info.LastTaskResult
    [pscustomobject]@{
        PSTypeName        = 'BloatKiller.TaskRunInfo'
        LastRunTime       = if ($null -ne $info.LastRunTime -and $info.LastRunTime -ge $never) { [datetime]$info.LastRunTime } else { $null }
        LastResult        = $result
        LastResultHex     = '0x{0:X8}' -f $result
        LastResultMeaning = $meanings[$result]
        NextRunTime       = if ($null -ne $info.NextRunTime) { [datetime]$info.NextRunTime } else { $null }
        MissedRuns        = [int]$info.NumberOfMissedRuns
    }
}
