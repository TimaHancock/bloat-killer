function Get-BkHostedService {
    <#
    .SYNOPSIS
        Lists the services running inside one process (for example one svchost.exe).

    .DESCRIPTION
        The "For svchost" section of the context card (PLAN.md section 4.1): it
        turns "svchost.exe uses 1 GB" into named services. Read the other way,
        it gives a service its process, so the card can show that process's CPU
        and memory. No system access: it reads the scan's service list.

        Process ID 0 (a stopped service has no process) matches nothing.

    .PARAMETER ProcessId
        The process.

    .PARAMETER Service
        The scan's services (BloatKiller.Service: Name, ProcessId, ...).

    .OUTPUTS
        BloatKiller.Service, sorted by Name.

    .EXAMPLE
        $scan = Invoke-BloatScan -Category Service
        Get-BkHostedService -ProcessId 1234 -Service $scan.Services | Select-Object Name, DisplayName
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Service')]
    param(
        [Parameter(Mandatory = $true)]
        [int] $ProcessId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [psobject[]] $Service
    )

    if ($ProcessId -eq 0) {
        return
    }
    @($Service | Where-Object { $null -ne $_ -and [int]$_.ProcessId -eq $ProcessId }) | Sort-Object -Property Name
}
