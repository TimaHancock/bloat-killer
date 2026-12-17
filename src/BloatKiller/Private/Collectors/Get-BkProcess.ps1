function Get-BkProcess {
    <#
    .SYNOPSIS
        Takes a read-only snapshot of every running process, with CPU, memory and lineage facts.

    .DESCRIPTION
        Queries Win32_Process (through Get-BkCimInstance) and returns one
        BloatKiller.Process object per process.

        Current CPU % needs two snapshots: CPU time only ever increases, so
        "current" means how much it increased over a short interval. The
        function takes a snapshot, waits -SampleSeconds, takes another, and
        compares them. Processes are matched on ProcessId + CreationDate, so a
        process ID that Windows reused during the interval is not compared
        with the old process.

        - Processes that exit during the interval are dropped.
        - Processes that start during the interval are kept, with CpuPercent = $null.
        - PID 0 (System Idle Process) is excluded: it is idle time, not a process.
        - Path and CommandLine are $null when Windows denies access (protected
          processes, or a non-elevated session).

        This function only reads. It never stops or changes anything.

    .PARAMETER SampleSeconds
        Interval between the two snapshots. Default 1 (similar to Task Manager).
        0 takes a single snapshot and leaves CpuPercent as $null.

    .OUTPUTS
        BloatKiller.Process

    .EXAMPLE
        Get-BkProcess | Sort-Object CpuPercent -Descending | Select-Object -First 10

        The ten processes using the most CPU right now.

    .EXAMPLE
        Get-BkProcess -SampleSeconds 0 | Sort-Object WorkingSetMB -Descending

        A quick snapshot (no CPU sampling), sorted by memory use.
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Process')]
    param(
        [ValidateRange(0, 60)]
        [int] $SampleSeconds = 1
    )

    # Only the properties we use: fewer properties = faster query.
    $properties = @(
        'ProcessId', 'ParentProcessId', 'Name', 'ExecutablePath', 'CommandLine',
        'CreationDate', 'SessionId', 'KernelModeTime', 'UserModeTime',
        'WorkingSetSize', 'PrivatePageCount', 'HandleCount', 'ThreadCount'
    )

    # Script blocks keep the helpers inside this one function (one function per file).
    $takeSnapshot = {
        try {
            @(Get-BkCimInstance -ClassName 'Win32_Process' -Property $properties |
                    Where-Object { $_.ProcessId -ne 0 })
        } catch {
            throw "Could not query Win32_Process: $($_.Exception.Message)"
        }
    }

    # A key that identifies one process *instance*: the PID alone is not enough,
    # because Windows reuses PIDs after a process exits.
    $getKey = {
        param($Process)
        $ticks = 0
        if ($null -ne $Process.CreationDate) {
            $ticks = ([datetime]$Process.CreationDate).Ticks
        }
        '{0}|{1}' -f $Process.ProcessId, $ticks
    }

    # Win32_Process reports CPU time in 100-nanosecond units; 10,000,000 = 1 second.
    $getCpuSeconds = {
        param($Process)
        ([double]$Process.KernelModeTime + [double]$Process.UserModeTime) / 10000000
    }

    $processorCount = Get-BkProcessorCount

    # --- 1. Snapshots -------------------------------------------------------
    $cpuBefore = @{}
    $intervalSeconds = 0
    if ($SampleSeconds -gt 0) {
        foreach ($process in (& $takeSnapshot)) {
            $cpuBefore[(& $getKey $process)] = & $getCpuSeconds $process
        }
        $sampleStart = Get-Date
        Start-Sleep -Seconds $SampleSeconds
    }

    $snapshot = & $takeSnapshot
    $now = Get-Date

    if ($SampleSeconds -gt 0) {
        # Use the measured interval (the queries themselves take time), unless
        # the clock did not move forward (e.g. a clock adjustment), in which
        # case fall back to the requested interval.
        $intervalSeconds = ($now - $sampleStart).TotalSeconds
        if ($intervalSeconds -le 0) {
            $intervalSeconds = $SampleSeconds
        }
    }

    # --- 2. Children per parent ---------------------------------------------
    # Group processes by ParentProcessId once, so counting children is a lookup
    # rather than a scan of the whole list for every process.
    $childrenByParent = @{}
    foreach ($process in $snapshot) {
        $parentId = [int]$process.ParentProcessId
        if (-not $childrenByParent.ContainsKey($parentId)) {
            $childrenByParent[$parentId] = New-Object -TypeName 'System.Collections.Generic.List[object]'
        }
        $childrenByParent[$parentId].Add($process)
    }

    # --- 3. Build one output object per process -----------------------------
    foreach ($process in $snapshot) {
        $processId = [int]$process.ProcessId
        $cpuSeconds = & $getCpuSeconds $process

        # Start time and uptime (unknown for a few system processes).
        $startTime = $null
        $uptime = $null
        if ($null -ne $process.CreationDate) {
            $startTime = [datetime]$process.CreationDate
            $uptime = $now - $startTime
        }

        # Current CPU %: only when the same process instance was in both snapshots.
        $cpuPercent = $null
        $key = & $getKey $process
        if ($SampleSeconds -gt 0 -and $cpuBefore.ContainsKey($key)) {
            $delta = $cpuSeconds - $cpuBefore[$key]
            if ($delta -ge 0) {
                $cpuPercent = [math]::Round($delta / ($intervalSeconds * $processorCount) * 100, 1)
            }
        }

        # Average CPU % since the process started.
        $cpuAveragePercent = $null
        if ($null -ne $uptime -and $uptime.TotalSeconds -gt 0) {
            $cpuAveragePercent = [math]::Round($cpuSeconds / $uptime.TotalSeconds / $processorCount * 100, 1)
        }

        # A child only counts if it started at or after its parent. An older
        # process pointing at this PID is an orphan of a previous process that
        # had the same (since reused) PID.
        $childCount = 0
        if ($childrenByParent.ContainsKey($processId)) {
            foreach ($child in $childrenByParent[$processId]) {
                if ([int]$child.ProcessId -eq $processId) {
                    continue
                }
                $childStart = $null
                if ($null -ne $child.CreationDate) {
                    $childStart = [datetime]$child.CreationDate
                }
                if (Test-BkStartedInOrder -Earlier $startTime -Later $childStart) {
                    $childCount++
                }
            }
        }

        [pscustomobject]@{
            PSTypeName        = 'BloatKiller.Process'
            ProcessId         = $processId
            ParentProcessId   = [int]$process.ParentProcessId
            Name              = [string]$process.Name
            Path              = $process.ExecutablePath
            CommandLine       = $process.CommandLine
            SessionId         = [int]$process.SessionId
            StartTime         = $startTime
            Uptime            = $uptime
            CpuSeconds        = [math]::Round($cpuSeconds, 1)
            CpuPercent        = $cpuPercent
            CpuAveragePercent = $cpuAveragePercent
            WorkingSetMB      = [math]::Round([double]$process.WorkingSetSize / 1MB, 1)
            PrivateMB         = [math]::Round([double]$process.PrivatePageCount / 1MB, 1)
            HandleCount       = [int]$process.HandleCount
            ThreadCount       = [int]$process.ThreadCount
            ChildCount        = $childCount
        }
    }
}
