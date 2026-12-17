function Get-BkLineage {
    <#
    .SYNOPSIS
        Finds the chain of parents that started a process, and the processes it started.

    .DESCRIPTION
        The Lineage section of the context card (PLAN.md section 4.1). No
        system access: it reads the process list from the scan, so the card
        explains the same snapshot the verdicts came from.

        Ancestors run from the oldest known ancestor down to the parent. The
        chain stops, with ParentMissing $true, when the parent's ID isn't in
        the list (it has exited) or belongs to a process that started after
        any process below it in the chain (Windows reused the ID; compared
        with the earliest start time known so far, so an unknown time in the
        middle can't let a reused ID through). An unknown start time is
        otherwise trusted (Test-BkStartedInOrder). ID 0 and a genuine loop
        (bad data) end the chain without ParentMissing. Children are the
        processes whose parent ID is this one and that started at or after it
        (or whose times are unknown), the same rule as the collector's
        ChildCount. Each ancestor and child carries its command line, so the
        card can show what started what and how.

    .PARAMETER ProcessId
        The process to describe.

    .PARAMETER Process
        The scan's processes (BloatKiller.Process: ProcessId, ParentProcessId,
        Name, Path, StartTime).

    .OUTPUTS
        BloatKiller.Lineage, or $null when the process isn't in the list.

    .EXAMPLE
        $scan = Invoke-BloatScan -Category Process
        Get-BkLineage -ProcessId 4242 -Process $scan.Processes
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Lineage')]
    param(
        [Parameter(Mandatory = $true)]
        [int] $ProcessId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [psobject[]] $Process
    )

    $byId = @{}
    foreach ($item in @($Process | Where-Object { $null -ne $_ })) {
        $byId[[int]$item.ProcessId] = $item
    }
    if (-not $byId.ContainsKey($ProcessId)) {
        return $null
    }

    $newProcessRef = {
        param([psobject] $Item)
        [pscustomobject]@{
            PSTypeName  = 'BloatKiller.ProcessRef'
            ProcessId   = [int]$Item.ProcessId
            Name        = $Item.Name
            Path        = $Item.Path
            CommandLine = $Item.CommandLine
            StartTime   = $Item.StartTime
        }
    }

    $self = $byId[$ProcessId]
    $ancestors = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $seen = @{ $ProcessId = $true }
    $parentMissing = $false
    $current = $self
    $earliest = $self.StartTime    # earliest known start time in the chain so far
    while ($true) {
        $parentId = [int]$current.ParentProcessId
        if ($parentId -eq 0) {
            break
        }
        $parent = $byId[$parentId]
        # Checked before the loop guard: a "loop" through a later process is
        # a reused ID, so the real parent is missing.
        if ($null -eq $parent -or -not (Test-BkStartedInOrder -Earlier $parent.StartTime -Later $earliest)) {
            $parentMissing = $true
            break
        }
        if ($seen.ContainsKey($parentId)) {
            break
        }
        $ancestors.Insert(0, (& $newProcessRef $parent))
        $seen[$parentId] = $true
        if ($null -ne $parent.StartTime -and ($null -eq $earliest -or $parent.StartTime -lt $earliest)) {
            $earliest = $parent.StartTime
        }
        $current = $parent
    }

    $children = @($byId.Values |
            Where-Object { [int]$_.ParentProcessId -eq $ProcessId -and [int]$_.ProcessId -ne $ProcessId -and (Test-BkStartedInOrder -Earlier $self.StartTime -Later $_.StartTime) } |
            Sort-Object -Property { [int]$_.ProcessId } |
            ForEach-Object { & $newProcessRef $_ })

    [pscustomobject]@{
        PSTypeName    = 'BloatKiller.Lineage'
        Ancestors     = $ancestors.ToArray()
        ParentMissing = $parentMissing
        Children      = $children
    }
}
