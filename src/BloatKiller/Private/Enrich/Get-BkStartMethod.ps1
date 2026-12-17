function Get-BkStartMethod {
    <#
    .SYNOPSIS
        Lists every start entry in a scan that runs the same program as an item.

    .DESCRIPTION
        The "How it starts" section of the context card (PLAN.md section 4.1).
        No system access of its own: it matches the item's program file(s)
        (Get-BkProgramFile) against the program files of the scan's services,
        startup entries and scheduled tasks, ignoring case. A vendor that
        starts the same program from a service, a task and a Run key shows up
        with all three.

        A program that runs other code (svchost, rundll32, dllhost, regsvr32,
        msiexec, wscript, cscript, mshta, powershell, pwsh, cmd, conhost,
        taskhostw, explorer) says nothing about what runs: every task that
        starts rundll32 is not the same program. For such an item, and for one
        whose program file can't be placed, ViaHostProgram tells which case it
        is and only the item itself is listed (if it is a start entry). Its
        arguments say what really runs.

        WMI event subscriptions are not collected (Epic 01), so WmiChecked is
        always $false. For a process, empty lists mean no start entry was
        found: its parent started it, or someone did by hand.

    .PARAMETER Item
        A process, service, startup entry or scheduled task from the scan.

    .PARAMETER Scan
        The scan (BloatKiller.ScanResult) the item came from.

    .OUTPUTS
        BloatKiller.StartMethods { ProgramFiles; ViaHostProgram; Services;
        StartupItems; ScheduledTasks; WmiChecked }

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

    $hostPrograms = @('svchost.exe', 'rundll32.exe', 'dllhost.exe', 'regsvr32.exe', 'msiexec.exe', 'wscript.exe',
        'cscript.exe', 'mshta.exe', 'powershell.exe', 'pwsh.exe', 'cmd.exe', 'conhost.exe', 'taskhostw.exe', 'explorer.exe')

    $programFiles = [string[]]@(Get-BkProgramFile -Item $Item)
    $viaHost = @($programFiles | Where-Object { $hostPrograms -contains ($_ -split '\\')[-1] }).Count -gt 0

    if ($viaHost -or $programFiles.Count -eq 0) {
        # Only the item itself, in the list of its own kind.
        $runsSame = { param($Candidate) [object]::ReferenceEquals($Candidate, $Item) }
    } else {
        $wanted = @{}    # PowerShell hashtables ignore case, as Windows paths do
        foreach ($file in $programFiles) {
            $wanted[$file] = $true
        }
        $runsSame = {
            param($Candidate)
            @(Get-BkProgramFile -Item $Candidate | Where-Object { $wanted.ContainsKey($_) }).Count -gt 0
        }
    }

    [pscustomobject]@{
        PSTypeName     = 'BloatKiller.StartMethods'
        ProgramFiles   = $programFiles
        ViaHostProgram = $viaHost
        Services       = @($Scan.Services | Where-Object { $null -ne $_ -and (& $runsSame $_) })
        StartupItems   = @($Scan.StartupItems | Where-Object { $null -ne $_ -and (& $runsSame $_) })
        ScheduledTasks = @($Scan.ScheduledTasks | Where-Object { $null -ne $_ -and (& $runsSame $_) })
        WmiChecked     = $false
    }
}
