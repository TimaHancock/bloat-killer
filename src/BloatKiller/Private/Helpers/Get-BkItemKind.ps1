function Get-BkItemKind {
    <#
    .SYNOPSIS
        Tells which kind of scan row an object is: Process, Service, StartupItem or ScheduledTask.

    .DESCRIPTION
        Read from the row's type name (BloatKiller.Process and so on), which
        the collectors set; a scan saved with Export-Clixml and read back
        (Deserialized.BloatKiller.Process) counts too. The one place that decides it, so per-kind logic
        (Get-BkProgramFile, the context card) agrees. Anything else is an
        error.

    .PARAMETER Item
        A row from a scan.

    .OUTPUTS
        System.String

    .EXAMPLE
        Get-BkItemKind -Item $scan.Services[0]

        Service
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Item
    )

    foreach ($kind in 'Process', 'Service', 'StartupItem', 'ScheduledTask') {
        $typeNames = $Item.PSObject.TypeNames
        if ($typeNames -contains "BloatKiller.$kind" -or $typeNames -contains "Deserialized.BloatKiller.$kind") {
            return $kind
        }
    }
    throw "Not a scan item (process, service, startup entry or scheduled task): $($Item.PSObject.TypeNames[0])."
}
