function Invoke-BloatScan {
    <#
    .SYNOPSIS
        Scans processes, services, startup items and scheduled tasks, read-only, and returns one result.

    .DESCRIPTION
        Runs the read-only collectors and returns a single BloatKiller.ScanResult
        holding what each one found, plus when the scan ran, how long it took,
        whether the session was elevated and any collector that failed.
        Nothing on the computer is changed.

        - Refuses to run in 32-bit PowerShell on 64-bit Windows, where Windows
          redirects registry and Program Files lookups and every path would be wrong.
        - Without admin rights it still runs, with a warning: some tasks and
          other users' process details are hidden from a normal session.
        - If one collector fails, the others still run; the failure is shown as
          a warning and recorded in Errors.

        Use -Verbose to see how long each category took and how many items it
        found, and details the collectors skip (locked registry keys,
        unreadable shortcuts, damaged tasks).

    .PARAMETER Category
        Which collectors to run: Process, Service, Startup, ScheduledTask.
        Default: all four.

    .PARAMETER SampleSeconds
        How long the process collector measures current CPU use (0-60).
        0 skips the measurement. Default: 1.

    .OUTPUTS
        BloatKiller.ScanResult

    .EXAMPLE
        $scan = Invoke-BloatScan
        $scan

        Runs a full scan and shows the summary (time, duration, counts, errors).

    .EXAMPLE
        (Invoke-BloatScan -Category Startup).StartupItems | Where-Object IsEnabled | Format-Table Name, Location, ExecutablePath

        Lists only enabled startup entries.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SampleSeconds', Justification = 'Used inside the Process collector scriptblock; the rule does not look into nested scriptblocks.')]
    [CmdletBinding()]
    [OutputType('BloatKiller.ScanResult')]
    param(
        [ValidateNotNullOrEmpty()]
        [ValidateSet('Process', 'Service', 'Startup', 'ScheduledTask')]
        [string[]] $Category = @('Process', 'Service', 'Startup', 'ScheduledTask'),

        [ValidateRange(0, 60)]
        [int] $SampleSeconds = 1
    )

    if (Test-BkIsWow64) {
        throw ('Invoke-BloatScan must run in 64-bit PowerShell. This window is 32-bit (x86), where Windows ' +
            'redirects registry and Program Files lookups, so the scan would report wrong paths. ' +
            'Open "Windows PowerShell" or "PowerShell 7" (not the x86 version) and try again.')
    }

    # Category -> collector. The result's property for each is named below.
    $collectors = [ordered]@{
        Process       = { Get-BkProcess -SampleSeconds $SampleSeconds }
        Service       = { Get-BkService }
        Startup       = { Get-BkStartup }
        ScheduledTask = { Get-BkScheduledTask }
    }
    # In table order, each once, however -Category was typed.
    $requested = [string[]]@($collectors.Keys | Where-Object { $Category -contains $_ })

    # Only the process and task collectors see less without admin rights.
    $isElevated = Test-BkIsElevated
    if (-not $isElevated -and ($requested -contains 'Process' -or $requested -contains 'ScheduledTask')) {
        Write-Warning ('Not running as administrator: some scheduled tasks, and the paths and command lines ' +
            'of other users'' processes, will be missing. Run PowerShell as administrator for a full scan.')
    }

    $startedAt = Get-Date
    # Every category starts empty, so one not run or failed is an empty list.
    $found = @{}
    foreach ($name in $collectors.Keys) {
        $found[$name] = @()
    }
    $errors = New-Object -TypeName 'System.Collections.Generic.List[object]'
    try {
        $step = 0
        foreach ($name in $requested) {
            Write-Progress -Activity 'BloatKiller scan' -Status "Collecting: $name" -PercentComplete ($step * 100 / $requested.Count)
            $step++
            # Per-category time, so -Verbose shows which collector is slow.
            # Only the collector runs inside the try, so a failure is never
            # blamed on the logging that follows it.
            $watch = [Diagnostics.Stopwatch]::StartNew()
            $failure = $null
            try {
                $found[$name] = @(& $collectors[$name])
            } catch {
                $failure = $_.Exception.Message
            }
            $seconds = $watch.Elapsed.TotalSeconds
            if ($null -eq $failure) {
                Write-Verbose ('{0}: {1} items in {2:N1} s' -f $name, $found[$name].Count, $seconds)
            } else {
                Write-Verbose ('{0} failed after {1:N1} s' -f $name, $seconds)
                Write-Warning "The $name scan failed and is left out of this result: $failure"
                $errors.Add([pscustomobject]@{
                        PSTypeName = 'BloatKiller.ScanError'
                        Category   = $name
                        Message    = $failure
                    })
            }
        }
    } finally {
        # Clears the progress bar even when a collector throws past its catch.
        Write-Progress -Activity 'BloatKiller scan' -Completed
    }
    $finishedAt = Get-Date

    [pscustomobject]@{
        PSTypeName     = 'BloatKiller.ScanResult'
        StartedAt      = $startedAt
        # In UTC, so a daylight-saving change mid-scan cannot skew it.
        Duration       = $finishedAt.ToUniversalTime() - $startedAt.ToUniversalTime()
        ComputerName   = $env:COMPUTERNAME
        IsElevated     = $isElevated
        Categories     = $requested
        Processes      = $found['Process']
        Services       = $found['Service']
        StartupItems   = $found['Startup']
        ScheduledTasks = $found['ScheduledTask']
        Errors         = $errors.ToArray()
    }
}
