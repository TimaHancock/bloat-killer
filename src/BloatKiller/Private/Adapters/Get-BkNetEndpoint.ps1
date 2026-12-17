function Get-BkNetEndpoint {
    <#
    .SYNOPSIS
        Lists one process's TCP connections and UDP endpoints (read-only).

    .DESCRIPTION
        Adapter around Get-NetTCPConnection and Get-NetUDPEndpoint (module
        NetTCPIP), both asked for this process only (-OwningProcess), so Windows
        does the filtering. Nothing is looked up on the network: addresses stay
        as numbers.

        Contract:
          - Each TCP connection or UDP endpoint -> one BloatKiller.NetEndpoint
            { Protocol ('TCP' or 'UDP'); LocalAddress; LocalPort; RemoteAddress;
              RemotePort; State }. State is the TCP state as text (Listen,
            Established, ...). UDP has no remote side or state: $null.
          - None found (Windows reports ObjectNotFound, also when the process
            has exited) -> nothing for that protocol.
          - Any other error -> thrown.

    .PARAMETER ProcessId
        The process.

    .OUTPUTS
        BloatKiller.NetEndpoint

    .EXAMPLE
        Get-BkNetEndpoint -ProcessId 4242
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.NetEndpoint')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [int] $ProcessId
    )

    foreach ($protocol in 'TCP', 'UDP') {
        $command = if ($protocol -eq 'TCP') { 'Get-NetTCPConnection' } else { 'Get-NetUDPEndpoint' }
        try {
            $rows = @(& $command -OwningProcess $ProcessId -ErrorAction Stop)
        } catch {
            if ($_.CategoryInfo.Category -ne [System.Management.Automation.ErrorCategory]::ObjectNotFound) {
                throw
            }
            continue
        }
        foreach ($row in $rows) {
            $isTcp = $protocol -eq 'TCP'
            [pscustomobject]@{
                PSTypeName    = 'BloatKiller.NetEndpoint'
                Protocol      = $protocol
                LocalAddress  = [string]$row.LocalAddress
                LocalPort     = [int]$row.LocalPort
                RemoteAddress = if ($isTcp) { [string]$row.RemoteAddress } else { $null }
                RemotePort    = if ($isTcp) { [int]$row.RemotePort } else { $null }
                State         = if ($isTcp) { [string]$row.State } else { $null }
            }
        }
    }
}
