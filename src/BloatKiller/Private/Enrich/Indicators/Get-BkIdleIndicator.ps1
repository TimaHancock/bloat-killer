function Get-BkIdleIndicator {
    <#
    .SYNOPSIS
        Looks for programs that start at sign-in and sit idle, and helpers kept running all the time.

    .DESCRIPTION
        One of the indicator families. No system access, and no second
        sample: it reads the CPU average, private memory and uptime on the
        process rows already on the card. A copy is settled when it has run
        for at least 30 minutes and its CPU average is known.

        Idle.LogonIdle is judged per card: the settled copies are added
        together (20 small browser copies still hold their sum). Only
        starts at sign-in count (enabled Run, RunOnce, PolicyRun,
        StartupFolder and PackagedApp entries, and enabled tasks with an
        enabled AtLogon trigger); services start at boot and do not.

        Idle.HelperAlwaysRunning needs a copy whose name matches a rule-set
        helper pattern and that has run for an hour. Windows' own files are
        spared. Returns at most one indicator per Id.

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context; Rules.HelperNamePatterns is read.

    .OUTPUTS
        BloatKiller.Indicator, zero or more.

    .EXAMPLE
        Get-BkIdleIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $settledMinutes = 30                                                    # (anchor G1)
    $idleCpuPercent = 1.0                                                   # (anchor G2)
    $heldMemoryMB = 50                                                      # (anchor G3)
    $alwaysRunningHours = 1                                                 # (anchor G4)
    $logonLocations = @('Run', 'RunOnce', 'PolicyRun', 'StartupFolder', 'PackagedApp')                      # (anchor G5)

    $rows = @(@($Card.Processes) | ForEach-Object { $_.Process })

    $settled = @($rows | Where-Object { $null -ne $_.Uptime -and $_.Uptime.TotalMinutes -ge $settledMinutes -and $null -ne $_.CpuAveragePercent })
    if ($settled.Count -gt 0 -and $null -ne $Card.StartMethods) {
        $logonEntries = @($Card.StartMethods.StartupItems | Where-Object { $_.IsEnabled -ne $false -and $logonLocations -contains $_.Location })
        $logonTasks = @($Card.StartMethods.ScheduledTasks | Where-Object { $_.IsEnabled -ne $false -and @($_.Triggers | Where-Object { $_.Type -eq 'AtLogon' -and $_.Enabled -ne $false }).Count -gt 0 })
        $logonStart = $logonEntries.Count -gt 0 -or $logonTasks.Count -gt 0                                     # (anchor G8)
        $totalCpu = ($settled | Measure-Object -Property CpuAveragePercent -Sum).Sum                            # (anchor G6)
        $totalMB = ($settled | Measure-Object -Property PrivateMB -Sum).Sum
        if ($logonStart -and $totalCpu -lt $idleCpuPercent -and $totalMB -ge $heldMemoryMB) {
            ConvertTo-BkIndicator -Id 'Idle.LogonIdle' -Category Bloat -Severity Low `
                -Detail ('{0} {1} running, {2:N0} MB in total, {3:N2} % CPU on average in total' -f $settled.Count, $(if ($settled.Count -eq 1) { 'copy' } else { 'copies' }), $totalMB, $totalCpu) `
                -Reason 'Starts when you sign in, then sits idle holding memory.'
        }
    }

    $isWindowsFile = $null -ne $Card.File -and $Card.File.IsOSBinary -eq $true    # (anchor G7)
    if (-not $isWindowsFile) {
        $patterns = @($Context.Rules.HelperNamePatterns)
        $helpers = @($rows | Where-Object {
                $name = [string]$_.Name
                $null -ne $_.Uptime -and $_.Uptime.TotalHours -ge $alwaysRunningHours -and @($patterns | Where-Object { $name -like $_ }).Count -gt 0
            })
        if ($helpers.Count -gt 0) {
            $detail = @($helpers | ForEach-Object { '{0} (up {1:N1} hours)' -f $_.Name, $_.Uptime.TotalHours }) -join '; '
            ConvertTo-BkIndicator -Id 'Idle.HelperAlwaysRunning' -Category Bloat -Severity Low -Detail $detail `
                -Reason 'An updater or helper kept running all the time.'
        }
    }
}
