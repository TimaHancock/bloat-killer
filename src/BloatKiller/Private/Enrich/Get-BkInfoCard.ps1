function Get-BkInfoCard {
    <#
    .SYNOPSIS
        Builds the context card for one scan item: what it is, where it came from, how it starts and what it is doing.

    .DESCRIPTION
        Joins the enrichers into one BloatKiller.InfoCard (PLAN.md section 4.1):
          - File (Identity, Trust): Get-BkFileInfo on the item's program file
            (the first one matched on, else the first one).
          - Origin: Get-BkOrigin against the installed programs given.
          - StartMethods (How it starts): Get-BkStartMethod, and for each task
            found there its run info (TaskRuns).
          - Processes (Lineage, Behaviour, For svchost): the running copies,
            each with its lineage, owner, network activity and hosted services.
            For a process: itself and every process running the same file.
            For a service: the process with its ProcessId. For a startup entry
            or task: the processes running its matched files (none for a host
            program such as rundll32: which copy is which can't be told).
            Owner and network are asked of Windows only if the process ID
            still belongs to the process the scan saw (same start time).
          - File is the item's own program, never a host program (rundll32,
            cmd...): for an entry that only runs a host, File and Origin are
            empty and its command says what runs.
          - KnowledgeBase, Verdict: not assessed yet (Phase 3).
          - Notes: the limits that apply to this card.

        Never throws for a part that fails: an owner Windows won't give, a
        network query error or a task deleted since the scan leaves that part
        empty with the reason beside it (OwnerError, NetworkError, Error), and
        the rest is filled.

    .PARAMETER Item
        A process, service, startup entry or scheduled task from the scan.

    .PARAMETER Scan
        The scan (BloatKiller.ScanResult) the item came from.

    .PARAMETER Program
        Installed programs (Get-BkInstalledProgram), read once by the caller
        for all its cards.

    .OUTPUTS
        BloatKiller.InfoCard

    .EXAMPLE
        $scan = Invoke-BloatScan
        Get-BkInfoCard -Item $scan.Services[0] -Scan $scan -Program (Get-BkInstalledProgram)
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.InfoCard')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Item,

        [Parameter(Mandatory = $true)]
        [psobject] $Scan,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [psobject[]] $Program
    )

    # Runs one live part: its value, or $null and the reason it failed.
    $attempt = {
        param([scriptblock] $Part)
        try {
            @{ Value = & $Part; Error = $null }
        } catch {
            @{ Value = $null; Error = $_.Exception.Message }
        }
    }

    $kind = Get-BkItemKind -Item $Item
    $processes = @($Scan.Processes | Where-Object { $null -ne $_ })
    $starts = Get-BkStartMethod -Item $Item -Scan $Scan

    # Identity, Trust, Origin
    $file = $null
    $origin = $null
    # The item's own program: never a host such as rundll32, whose signature
    # would describe Windows, not what it runs (the Command shows that).
    $mainFile = @($starts.MatchedFiles) | Select-Object -First 1
    if ($null -ne $mainFile) {
        $file = Get-BkFileInfo -Path $mainFile
        if ($file.Path) {
            $origin = Get-BkOrigin -Path $file.Path -Program $Program
        }
    }

    # How it starts: when each task found last ran and runs next
    $taskRuns = @(foreach ($task in $starts.ScheduledTasks) {
            $run = & $attempt { Get-BkScheduledTaskRunInfo -TaskPath $task.Path -TaskName $task.Name }
            if ($null -eq $run.Value -and $null -eq $run.Error) {
                $run.Error = 'The task is gone: deleted since the scan.'
            }
            [pscustomobject]@{
                PSTypeName = 'BloatKiller.TaskRun'
                Task       = $task.FullName
                RunInfo    = $run.Value
                Error      = $run.Error
            }
        })

    # Running copies
    $copies = if ($kind -eq 'Service') {
        if ($Item.ProcessId) {
            $processes | Where-Object { [int]$_.ProcessId -eq [int]$Item.ProcessId }
        }
    } else {
        if ($kind -eq 'Process') {
            $Item
        }
        $processes | Where-Object { Test-BkRunsAnyFile -Item $_ -Path $starts.MatchedFiles }
    }
    $seen = @{}
    $running = @(foreach ($copy in @($copies | Where-Object { $null -ne $_ })) {
            $id = [int]$copy.ProcessId
            if ($seen.ContainsKey($id)) {
                continue
            }
            $seen[$id] = $true
            # Owner and network are asked of Windows now, by ID: only if the ID
            # still belongs to the process the scan saw (IDs are reused).
            $live = & $attempt { Get-BkCimInstance -ClassName 'Win32_Process' -Filter "ProcessId = $id" }
            $gone = if ($live.Error) {
                "Could not check the process is still running: $($live.Error)"
            } elseif ($null -eq $live.Value) {
                'The process has exited since the scan.'
            } elseif ($null -ne $copy.StartTime -and $null -ne $live.Value.CreationDate -and [datetime]$live.Value.CreationDate -ne [datetime]$copy.StartTime) {
                'The process has exited since the scan; its ID now belongs to another process.'
            }
            if ($gone) {
                $owner = @{ Value = $null; Error = $gone }
                $network = @{ Value = $null; Error = $gone }
            } else {
                $owner = & $attempt { Get-BkProcessOwner -ProcessId $id }
                if ($null -eq $owner.Value -and $null -eq $owner.Error) {
                    $owner.Error = 'The process has exited since the scan.'
                }
                $network = & $attempt { Get-BkNetworkActivity -ProcessId $id }
            }
            [pscustomobject]@{
                PSTypeName     = 'BloatKiller.RunningProcess'
                Process        = $copy
                Lineage        = Get-BkLineage -ProcessId $id -Process $processes
                Owner          = $owner.Value
                OwnerError     = $owner.Error
                Network        = $network.Value
                NetworkError   = $network.Error
                HostedServices = @(Get-BkHostedService -ProcessId $id -Service $Scan.Services)
            }
        })

    $notes = @(
        'WMI event subscriptions are not checked: a program started that way shows no start entry.'
        if ($starts.ViaHostProgram) {
            'It runs through a host program (such as rundll32, cmd or a script host): its arguments say what really runs, and other entries using the same host are not listed.'
        }
        if (-not $Scan.IsElevated) {
            'Not run as administrator: owners, paths and some tasks of other users may be missing.'
        }
        $missing = @('Process', 'Service', 'Startup', 'ScheduledTask' | Where-Object { @($Scan.Categories) -notcontains $_ })
        $missing += @($Scan.Errors | Where-Object { $null -ne $_ } | ForEach-Object { $_.Category })
        if ($missing.Count -gt 0) {
            'The scan has no {0} (not scanned, or failed): sections that need them may be empty.' -f (($missing | Select-Object -Unique) -join ', ')
        }
    )

    [pscustomobject]@{
        PSTypeName    = 'BloatKiller.InfoCard'
        Kind          = $kind
        Name          = if ($kind -eq 'ScheduledTask') { $Item.FullName } else { $Item.Name }
        Item          = $Item
        File          = $file
        Origin        = $origin
        StartMethods  = $starts
        TaskRuns      = $taskRuns
        Processes     = $running
        KnowledgeBase = 'Not assessed yet (Phase 3)'
        Verdict       = 'Not assessed yet (Phase 3)'
        Notes         = $notes
    }
}
