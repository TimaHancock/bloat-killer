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
          - None found (the cmdlet's own "not found" error, error ID
            CmdletizationQuery_NotFound_OwningProcess, also when the process
            has exited) -> nothing for that protocol.
          - Process ID 0 (System Idle) -> nothing, no query: Windows lists
            closed connections waiting to time out under ID 0; they belong to
            no process.
          - Any other error, including a missing NetTCPIP module -> thrown.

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

    if ($ProcessId -eq 0) {
        return
    }
    $commands = [ordered]@{ TCP = 'Get-NetTCPConnection'; UDP = 'Get-NetUDPEndpoint' }
    foreach ($protocol in $commands.Keys) {
        $command = $commands[$protocol]
        $isTcp = $protocol -eq 'TCP'
        try {
            $rows = @(& $command -OwningProcess $ProcessId -ErrorAction Stop)
        } catch {
            # Match the error ID, not only the category: a missing command is also ObjectNotFound.
            if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*') {
                throw
            }
            continue
        }
        foreach ($row in $rows) {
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
