function Get-BloatInfo {
    <#
    .SYNOPSIS
        Shows the context card for a process, service, startup entry or scheduled task: what it is, where it came from, how it starts and what it is doing.

    .DESCRIPTION
        Read-only. For each item, one card (BloatKiller.InfoCard) with:
          - Identity and trust: the file's description, company, version,
            signature and SHA-256.
          - Origin: the installed program or Store package it belongs to.
          - How it starts: every service, startup entry and scheduled task
            that runs the same program, and when its tasks last ran and run
            next. WMI event subscriptions are not checked.
          - The running copies: parent chain, children, account, CPU and
            memory (from the scan), listening ports and connections, and the
            services inside a shared svchost.
          - Knowledge base and verdict: not assessed yet (a later phase).

        By name, it matches process names (with or without .exe), service
        names and display names, startup entry names and scheduled task names
        or full paths (\Folder\Task). Wildcards work. Running copies of one
        program give one card, except programs that host others (svchost,
        rundll32, node...): each copy of those is its own card. A name with
        no match, or a pattern that isn't valid, is reported as an error; the
        other names are still answered.

        Without -Scan it runs Invoke-BloatScan once first (tens of seconds).
        Pass a scan you already have to skip that, and so the card explains
        the same snapshot you are looking at.

        A part Windows won't give (for example another account's owner when
        not run as administrator) is left empty with the reason on the card.
        Refuses to run in 32-bit PowerShell on 64-bit Windows, like
        Invoke-BloatScan.

    .PARAMETER Name
        What to look up, by name. Wildcards (*, ?) work.

    .PARAMETER InputObject
        Scan rows, from the pipeline: $scan.Services | Where-Object ... |
        Get-BloatInfo -Scan $scan. One card per row.

    .PARAMETER Scan
        The scan to read (from Invoke-BloatScan). Required with pipeline
        input; by name, a new scan is run when it's left out.

    .OUTPUTS
        BloatKiller.InfoCard

    .EXAMPLE
        Get-BloatInfo FakeUpdater

        Scans, then shows a card for every process, service, startup entry
        and task named FakeUpdater.

    .EXAMPLE
        $scan = Invoke-BloatScan
        Get-BloatInfo 'Fake*' -Scan $scan

        Reuses a scan; every item whose name starts with Fake.

    .EXAMPLE
        $scan = Invoke-BloatScan
        $scan.StartupItems | Where-Object IsEnabled | Get-BloatInfo -Scan $scan

        A card for each enabled startup entry.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Name')]
    [OutputType('BloatKiller.InfoCard')]
    param(
        [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Name')]
        [ValidateNotNullOrEmpty()]
        [string[]] $Name,

        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ParameterSetName = 'Item')]
        [psobject] $InputObject,

        [Parameter(ParameterSetName = 'Name')]
        [Parameter(Mandatory = $true, ParameterSetName = 'Item')]
        [psobject] $Scan
    )

    begin {
        Assert-BkNotWow64 -CommandName 'Get-BloatInfo'
        if ($null -eq $Scan) {
            Write-Verbose 'No -Scan given: running Invoke-BloatScan first.'
            $Scan = Invoke-BloatScan
        }
        # Read once for every card of this call.
        $programs = @(Get-BkInstalledProgram)
    }

    process {
        # A card that can't be built (not a scan row) is reported; the rest go on.
        $cardOf = {
            param($Row)
            try {
                Get-BkInfoCard -Item $Row -Scan $Scan -Program $programs
            } catch {
                Write-Error -Message "No card for this item: $($_.Exception.Message)" -TargetObject $Row
            }
        }
        if ($PSCmdlet.ParameterSetName -eq 'Item') {
            & $cardOf $InputObject
            return
        }

        # One card per item, and one per program for its running copies; but
        # each copy of a host (svchost, rundll32, node...) is its own card,
        # as each runs something different.
        $keyOf = {
            param($Row)
            switch (Get-BkItemKind -Item $Row) {
                'Process' {
                    if ($Row.Path -and -not (Test-BkHostProgram -Path $Row.Path)) { "Process|$($Row.Path)" } else { "Process|$($Row.ProcessId)" }
                }
                'Service' { "Service|$($Row.Name)" }
                'StartupItem' { "StartupItem|$($Row.Source)|$($Row.Name)" }
                'ScheduledTask' { "ScheduledTask|$($Row.FullName)" }
            }
        }
        $picked = @{}    # PowerShell hashtables ignore case, as Windows names and paths do
        foreach ($pattern in $Name) {
            try {
                # Checks the pattern once: inside Where-Object a bad one would
                # give an error per row instead of stopping here.
                $null = [System.Management.Automation.WildcardPattern]::new($pattern).IsMatch('')
            } catch {
                Write-Error -Message "'$pattern' is not a valid name pattern: $($_.Exception.Message)" -Category InvalidArgument -TargetObject $pattern
                continue
            }
            $hits = @(
                # A process by its name with or without .exe
                $Scan.Processes | Where-Object { $null -ne $_ -and ($_.Name -like $pattern -or ($_.Name -replace '\.exe$', '') -like $pattern) }
                $Scan.Services | Where-Object { $null -ne $_ -and ($_.Name -like $pattern -or $_.DisplayName -like $pattern) }
                $Scan.StartupItems | Where-Object { $null -ne $_ -and $_.Name -like $pattern }
                $Scan.ScheduledTasks | Where-Object { $null -ne $_ -and ($_.Name -like $pattern -or $_.FullName -like $pattern) }
            )
            if ($hits.Count -eq 0) {
                Write-Error -Message "Nothing named '$pattern' in the scan (processes, services, startup entries, scheduled tasks)." -Category ObjectNotFound -TargetObject $pattern
                continue
            }
            foreach ($row in $hits) {
                $key = & $keyOf $row
                if (-not $picked.ContainsKey($key)) {
                    $picked[$key] = $true
                    & $cardOf $row
                }
            }
        }
    }
}
