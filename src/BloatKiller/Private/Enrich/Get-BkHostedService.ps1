function Get-BkHostedService {
    <#
    .SYNOPSIS
        Lists the services running inside one process (for example one svchost.exe).

    .DESCRIPTION
        The "For svchost" section of the context card (PLAN.md section 4.1): it
        turns "svchost.exe uses 1 GB" into named services. No system access: it
        reads the scan's service list. (The card joins the other way itself: a
        service's ProcessId finds its process, for CPU and memory.)

        A stopped service has no process (ProcessId $null): $null or 0 matches
        nothing.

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
        [AllowNull()]
        [Nullable[int]] $ProcessId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [psobject[]] $Service
    )

    # $null or 0: a stopped service, no process
    if (-not $ProcessId) {
        return
    }
    @($Service | Where-Object { $null -ne $_ -and $null -ne $_.ProcessId -and [int]$_.ProcessId -eq $ProcessId }) | Sort-Object -Property Name
}
