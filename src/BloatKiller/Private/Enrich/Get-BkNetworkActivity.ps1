function Get-BkNetworkActivity {
    <#
    .SYNOPSIS
        Tells which ports a process listens on and which connections it has open.

    .DESCRIPTION
        The network part of the context card's Behaviour section (PLAN.md
        section 4.1), from Get-BkNetEndpoint.

        Listening: TCP in state Listen, and every UDP endpoint (UDP has no
        connections; an open port is all there is, so a client's UDP port, such
        as a browser's or a DNS lookup's, is listed too). NetworkReachable is $false
        for a loopback address (127.x.x.x, ::1, also IPv4 loopback written as
        IPv6), so only programs on this computer can connect; $true otherwise,
        including 0.0.0.0 and :: (every network card). The firewall may still
        block a reachable port: this says what the program asked for.

        Connections: TCP in any other state except Bound (which has no remote
        side). IsLoopback says the other end is a program on this computer: a
        loopback address, or the connection's own local address. (Another
        address of this computer is not recognised.)

        An address that does not parse counts as not loopback. Addresses are
        sorted as text.

    .PARAMETER ProcessId
        The process.

    .OUTPUTS
        BloatKiller.NetworkActivity { Listening; Connections }
          Listening:   BloatKiller.ListeningPort { Protocol; Address; Port; NetworkReachable },
                       sorted by protocol, port, address.
          Connections: BloatKiller.Connection { LocalPort; RemoteAddress; RemotePort; State; IsLoopback },
                       sorted by remote address, remote port, local port.

    .EXAMPLE
        (Get-BkNetworkActivity -ProcessId 4242).Listening | Where-Object NetworkReachable
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.NetworkActivity')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [int] $ProcessId
    )

    $isLoopback = {
        param([string] $Text)
        $address = $null
        if (-not [System.Net.IPAddress]::TryParse($Text, [ref]$address)) {
            return $false
        }
        # Windows PowerShell 5.1 (.NET Framework) does not see ::ffff:127.0.0.1 as loopback.
        if ($address.IsIPv4MappedToIPv6) {
            $address = $address.MapToIPv4()
        }
        [System.Net.IPAddress]::IsLoopback($address)
    }

    $endpoints = @(Get-BkNetEndpoint -ProcessId $ProcessId)

    $listening = @(
        $endpoints | Where-Object { $_.Protocol -eq 'UDP' -or $_.State -eq 'Listen' } | ForEach-Object {
            [pscustomobject]@{
                PSTypeName       = 'BloatKiller.ListeningPort'
                Protocol         = $_.Protocol
                Address          = $_.LocalAddress
                Port             = $_.LocalPort
                NetworkReachable = -not (& $isLoopback $_.LocalAddress)
            }
        } | Sort-Object -Property Protocol, Port, Address
    )
    $connections = @(
        $endpoints | Where-Object { $_.Protocol -eq 'TCP' -and $_.State -notin 'Listen', 'Bound' } | ForEach-Object {
            [pscustomobject]@{
                PSTypeName    = 'BloatKiller.Connection'
                LocalPort     = $_.LocalPort
                RemoteAddress = $_.RemoteAddress
                RemotePort    = $_.RemotePort
                State         = $_.State
                IsLoopback    = (& $isLoopback $_.RemoteAddress) -or $_.RemoteAddress -eq $_.LocalAddress
            }
        } | Sort-Object -Property RemoteAddress, RemotePort, LocalPort
    )

    [pscustomobject]@{
        PSTypeName  = 'BloatKiller.NetworkActivity'
        Listening   = $listening
        Connections = $connections
    }
}
