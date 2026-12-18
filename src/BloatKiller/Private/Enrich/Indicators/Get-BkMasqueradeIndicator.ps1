function Get-BkMasqueradeIndicator {
    <#
    .SYNOPSIS
        Flags a program named like a core Windows process but in the wrong folder, or one letter off.

    .DESCRIPTION
        Reads only the card and the context (Context.Rules.CoreProcesses); no
        system access. The program paths are the card's StartMethods.ProgramFiles,
        a service's own ExecutablePath (its ServiceDll is listed instead of a
        fake svchost.exe) and the path of each running copy. A fake svchost.exe
        is a host program by name, so the card's File is $null for it and the
        paths must come from more than File. Only full paths are judged.

        A path's base name is its file name without the last extension, so
        svchost.scr counts as svchost.

        Masquerade.WrongFolder (High): the base name is a core process's but
        the path is not one of that process's folders. A subfolder of System32
        is not System32.

        Masquerade.NearMiss: the base name is not a core name, has 5 or more
        letters and is exactly one edit from a core name (scvhost, lsasss,
        expl0rer). High, or Medium when the path is the card's File and its
        signature is Valid (a vendor's own service.exe is near services.exe).

        At most one indicator per Id; the paths are in Detail.

    .PARAMETER Card
        The BloatKiller.InfoCard.

    .PARAMETER Context
        The BloatKiller.IndicatorContext.

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        Get-BkMasqueradeIndicator -Card $card -Context $context
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Used inside ForEach-Object scriptblocks; the rule does not look into nested scriptblocks.')]
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $minimumLength = 5                                                      # (anchor B4)

    $paths = @($Card.StartMethods.ProgramFiles)
    if ($Card.Kind -eq 'Service') { $paths += $Card.Item.ExecutablePath }  # (anchor B6)
    $paths += @($Card.Processes | Where-Object { $null -ne $_ } | ForEach-Object { $_.Process.Path })

    $seen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    $fullPaths = @($paths | ForEach-Object { ConvertTo-BkWindowsPath $_ } | Where-Object { $_ -and $_.Contains('\') -and $seen.Add($_) })
    $filePath = if ($null -ne $Card.File) { ConvertTo-BkWindowsPath $Card.File.Path }

    $cores = @(@($Context.Rules.CoreProcesses) | ForEach-Object {
            [pscustomobject]@{ Core = $_; Base = ($_.Name -replace '\.[^.]*$', '').ToLowerInvariant() }
        })

    $wrongFolder = @()
    $nearMiss = @()
    foreach ($path in $fullPaths) {
        $leaf = $path.Substring($path.LastIndexOf('\') + 1)
        $base = ($leaf -replace '\.[^.]*$', '').ToLowerInvariant()         # (anchor B2)

        $match = $cores | Where-Object { $_.Base -eq $base } | Select-Object -First 1
        if ($match) {
            $core = $match.Core
            $expected = @($core.Folders | ForEach-Object { '{0}\{1}' -f $_.TrimEnd('\'), $core.Name })
            if ($expected -notcontains $path) {                             # (anchor B3)
                $wrongFolder += [pscustomobject]@{ Core = $core; Detail = '{0} (expected {1})' -f $path, ($expected -join ' or ') }
            }
        } elseif ($base.Length -ge $minimumLength) {
            foreach ($candidate in $cores) {
                $coreBase = $candidate.Base
                if ((Get-BkEditDistance -Left $base -Right $coreBase) -eq 1) {          # (anchor B5)
                    $severity = if ($null -ne $Card.File -and $path -eq $filePath -and $Card.File.SignatureStatus -eq 'Valid') { 'Medium' } else { 'High' }    # (anchor B7)
                    $nearMiss += [pscustomobject]@{ Core = $candidate.Core; Severity = $severity; Detail = $path }
                    break
                }
            }
        }
    }

    if ($wrongFolder.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Masquerade.WrongFolder' -Category Malicious -Severity High `
            -Reason ('Has the name of a core Windows process ({0}) but is not in its folder.' -f $wrongFolder[0].Core.Name) `
            -Detail (($wrongFolder | ForEach-Object { $_.Detail }) -join '; ')
    }

    if ($nearMiss.Count -gt 0) {
        $worst = if ($nearMiss.Severity -contains 'High') { 'High' } else { 'Medium' }
        ConvertTo-BkIndicator -Id 'Masquerade.NearMiss' -Category Malicious -Severity $worst `
            -Reason ('Its name is one letter away from the core Windows process {0}.' -f $nearMiss[0].Core.Name) `
            -Detail (($nearMiss | ForEach-Object { $_.Detail }) -join '; ')
    }
}
