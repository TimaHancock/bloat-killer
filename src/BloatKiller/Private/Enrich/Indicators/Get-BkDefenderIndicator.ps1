function Get-BkDefenderIndicator {
    <#
    .SYNOPSIS
        Flags an item whose file Microsoft Defender has detected before.

    .DESCRIPTION
        Indicator family: Defender.Detected (Malicious, High), at most one per
        card, with every matching detection in the Detail. The item's files are
        the card's file, its program files and its running copies' paths,
        compared with each detection's paths ignoring case and slash style.
        Gives nothing when Context.Detections is $null (Defender was not read:
        "not checked", never "clean"). Reads only the card and the context.

    .PARAMETER Card
        The BloatKiller.InfoCard.

    .PARAMETER Context
        The BloatKiller.IndicatorContext.

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        Get-BkDefenderIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    if ($null -eq $Context.Detections) { return }

    $itemFiles = @{}    # ignores case
    foreach ($path in @($Card.StartMethods.ProgramFiles) + @($Card.File | Where-Object { $_ } | ForEach-Object { $_.Path }) + @($Card.Processes | ForEach-Object { $_.Process.Path })) {    # (anchor M1; ForEach-Object, not member access, which strict mode refuses on an empty list)
        $clean = ConvertTo-BkWindowsPath -Path $path
        if ($clean) { $itemFiles[$clean] = $true }
    }

    $details = foreach ($detection in $Context.Detections) {
        $hit = @($detection.Paths | Where-Object { $itemFiles.ContainsKey((ConvertTo-BkWindowsPath -Path $_)) })          # (anchor M2)
        if ($hit.Count -gt 0) {
            $succeeded = if ($detection.ActionSuccess) { 'yes' } else { 'no' }
            'Threat {0}, first detected {1:yyyy-MM-dd}, Defender''s action succeeded: {2}: {3}' -f $detection.ThreatId, $detection.DetectedAt, $succeeded, ($hit -join ', ')
        }
    }

    if (@($details).Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Defender.Detected' -Category Malicious -Severity High -Reason 'Microsoft Defender has detected this file before.' -Detail ($details -join '; ')
    }
}
