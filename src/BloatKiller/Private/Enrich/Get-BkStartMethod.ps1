function Get-BkStartMethod {
    <#
    .SYNOPSIS
        Lists every start entry in a scan that runs the same program as an item.

    .DESCRIPTION
        The "How it starts" section of the context card (PLAN.md section 4.1).
        It reads nothing itself; Get-BkProgramFile searches disk for bare
        names (powershell.exe). It matches the item's program file(s)
        (Get-BkProgramFile) against the program files of the scan's services,
        startup entries and scheduled tasks, ignoring case. A vendor that
        starts the same program from a service, a task and a Run key shows up
        with all three.

        A program that runs other code (Windows hosts such as svchost,
        rundll32 and cmd, script hosts, and runtimes such as Java, Python and
        Node) says nothing about what runs: every task that starts rundll32 is
        not the same program. Such files are not matched; ViaHostProgram says
        the item has one. When nothing else is left (or the program file can't
        be placed), only the item itself is listed, if it is a start entry.
        Its arguments say what really runs. A task that runs cmd.exe and
        C:\Vendor\agent.exe is still matched by agent.exe.

        WMI event subscriptions are not collected (Epic 01), so WmiChecked is
        always $false. For a process, empty lists mean no start entry was
        found: its parent started it, or someone did by hand.

    .PARAMETER Item
        A process, service, startup entry or scheduled task from the scan.

    .PARAMETER Scan
        The scan (BloatKiller.ScanResult) the item came from.

    .OUTPUTS
        BloatKiller.StartMethods { ProgramFiles; MatchedFiles; ViaHostProgram;
        Services; StartupItems; ScheduledTasks; WmiChecked }. MatchedFiles are
        the program files used for matching (hosts left out); the card uses
        them to find running copies the same way.

    .EXAMPLE
        $scan = Invoke-BloatScan
        $item = $scan.Processes | Where-Object Name -EQ 'fakeapp.exe' | Select-Object -First 1
        Get-BkStartMethod -Item $item -Scan $scan
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.StartMethods')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Item,

        [Parameter(Mandatory = $true)]
        [psobject] $Scan
    )

    $hostPrograms = @(
        # Windows hosts and launchers
        'svchost.exe', 'rundll32.exe', 'dllhost.exe', 'regsvr32.exe', 'msiexec.exe', 'conhost.exe', 'taskhostw.exe',
        'explorer.exe', 'cmd.exe', 'wmic.exe', 'schtasks.exe', 'forfiles.exe',
        # Script hosts and runtimes
        'wscript.exe', 'cscript.exe', 'mshta.exe', 'powershell.exe', 'pwsh.exe', 'java.exe', 'javaw.exe',
        'python.exe', 'pythonw.exe', 'py.exe', 'pyw.exe', 'node.exe'
    )

    $programFiles = [string[]]@(Get-BkProgramFile -Item $Item)
    $ownFiles = @($programFiles | Where-Object { $hostPrograms -notcontains ($_ -split '\\')[-1] })
    $viaHost = $ownFiles.Count -lt $programFiles.Count

    if ($ownFiles.Count -eq 0) {
        # Only the item itself, in the list of its own kind.
        $runsSame = { param($Candidate) [object]::ReferenceEquals($Candidate, $Item) }
    } else {
        $wanted = @{}    # PowerShell hashtables ignore case, as Windows paths do
        foreach ($file in $ownFiles) {
            $wanted[$file] = $true
        }
        $runsSame = {
            param($Candidate)
            @(Get-BkProgramFile -Item $Candidate | Where-Object { $wanted.ContainsKey($_) }).Count -gt 0
        }
    }

    $pick = { param($List) $List | Where-Object { $null -ne $_ -and (& $runsSame $_) } }
    [pscustomobject]@{
        PSTypeName     = 'BloatKiller.StartMethods'
        ProgramFiles   = $programFiles
        MatchedFiles   = [string[]]$ownFiles
        ViaHostProgram = $viaHost
        Services       = @(& $pick $Scan.Services)
        StartupItems   = @(& $pick $Scan.StartupItems)
        ScheduledTasks = @(& $pick $Scan.ScheduledTasks)
        WmiChecked     = $false
    }
}
