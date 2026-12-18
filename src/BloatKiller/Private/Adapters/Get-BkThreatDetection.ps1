function Get-BkThreatDetection {
    <#
    .SYNOPSIS
        Lists what Microsoft Defender has already detected, without scanning.

    .DESCRIPTION
        Adapter around Get-MpThreatDetection (it only lists past detections and
        starts no scan), so tests can fake it.

        Contract:
          - Detections exist     -> BloatKiller.ThreatDetection[].
          - None                 -> an empty array.
          - Defender can't be asked (cmdlet missing, Defender off or replaced by
            another antivirus, access refused) -> $null, with a Write-Verbose line
            giving Windows' reason. Never throws.

        Each ThreatDetection has ThreatId, Paths (the file resources, cleaned),
        DetectedAt and ActionSuccess.

    .OUTPUTS
        BloatKiller.ThreatDetection[], or $null.

    .EXAMPLE
        Get-BkThreatDetection -Verbose
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.ThreatDetection')]
    param()

    try {
        $raw = @(Get-MpThreatDetection -ErrorAction Stop)                   # (anchor L1)
    } catch {
        Write-Verbose "Defender's detections could not be read: $($_.Exception.Message)"
        return $null
    }

    $detections = foreach ($detection in $raw) {
        $paths = @($detection.Resources | ForEach-Object { if ([string]$_ -match '^(file|containerfile):_(.+)$') { ConvertTo-BkWindowsPath -Path $Matches[2] } })    # (anchor L2)
        [pscustomobject]@{
            PSTypeName    = 'BloatKiller.ThreatDetection'
            ThreatId      = $detection.ThreatID
            Paths         = [string[]]$paths
            DetectedAt    = $detection.InitialDetectionTime
            ActionSuccess = [bool]$detection.ActionSuccess
        }
    }
    , [object[]]@($detections)                                              # (anchor L3: an empty list stays a list, not $null)
}
