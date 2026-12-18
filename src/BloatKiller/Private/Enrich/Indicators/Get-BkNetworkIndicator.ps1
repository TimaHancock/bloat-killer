function Get-BkNetworkIndicator {
    <#
    .SYNOPSIS
        Looks for network signs: an unsigned program listening, or an unowned program connecting out.

    .DESCRIPTION
        One of the indicator families. No system access: it reads the network
        part of each running copy on the card. A copy whose network part was
        not read is skipped, and so is process ID 4 (System): ports opened
        through Windows' HTTP service belong to it, shared by many programs.
        Only TCP listeners that the network can reach count; UDP never does
        (every DNS lookup holds a UDP port). Returns at most one indicator
        per Id, with the evidence in Detail.

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context; InstalledPrograms is read. An empty list
        means the owners were not read, so "no owner" is not judged.

    .OUTPUTS
        BloatKiller.Indicator, zero or more.

    .EXAMPLE
        Get-BkNetworkIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    if ($null -eq $Card.File) { return }

    $ports = [System.Collections.Generic.List[string]]::new()
    $remotes = [System.Collections.Generic.List[string]]::new()
    foreach ($copy in @($Card.Processes)) {
        if ($null -eq $copy.Network) { continue }
        if ([int]$copy.Process.ProcessId -eq 4) { continue }                    # (anchor F1)
        $listeners = @($copy.Network.Listening | Where-Object { $_.Protocol -eq 'TCP' -and $_.NetworkReachable })    # (anchor F2)
        $outbound = @($copy.Network.Connections | Where-Object { -not $_.IsLoopback })                              # (anchor F3)
        foreach ($listener in $listeners) { $ports.Add(('TCP {0}' -f $listener.Port)) }
        foreach ($connection in $outbound) { $remotes.Add(('{0}:{1}' -f $connection.RemoteAddress, $connection.RemotePort)) }
    }

    $status = [string]$Card.File.SignatureStatus
    if ($ports.Count -gt 0 -and $status -and $status -ne 'Valid') {
        ConvertTo-BkIndicator -Id 'Network.UnsignedListener' -Category Malicious -Severity Medium -Detail ($ports -join ', ') `
            -Reason 'Not validly signed, yet listening for connections from the network.'
    }

    $unowned = $null -eq $Card.Origin -and $Card.File.IsOSBinary -ne $true -and @($Context.InstalledPrograms).Count -gt 0    # (anchor F4)
    if ($remotes.Count -gt 0 -and $Card.File.Exists -eq $true -and $unowned) {
        $shown = @($remotes | Select-Object -First 5) -join ', '
        if ($remotes.Count -gt 5) { $shown += ' and {0} more' -f ($remotes.Count - 5) }
        ConvertTo-BkIndicator -Id 'Network.UnownedOutbound' -Category Malicious -Severity Medium -Detail $shown `
            -Reason 'Connects out to the network and no installed program owns it.'
    }
}
