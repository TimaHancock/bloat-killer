function Get-BkVendorIndicator {
    <#
    .SYNOPSIS
        Indicators that compare who made a program with who signed it or what else is installed with it.

    .DESCRIPTION
        Reads the card and the context's scan and installed programs only: no
        disk, no registry. Returns none or more BloatKiller.Indicator, at
        most one per Id:
          Vendor.SignerMismatch  a valid signature by one vendor on a file
                                 that claims another (Medium)
          Vendor.BeltAndBraces   one installed program with an enabled service,
                                 scheduled task and startup entry in its install
                                 folder (Low)
          Vendor.Bundled         1 to 3 other programs from other publishers
                                 installed the same day, not the first install
                                 day (Low)
        Two names are the same vendor when their first meaningful word matches
        (legal words like Inc and Corporation, and punctuation, are ignored).
        Anything that can't be checked (a missing part, an empty installed
        list, a partial scan) gives nothing.

    .PARAMETER Card
        A BloatKiller.InfoCard.

    .PARAMETER Context
        A BloatKiller.IndicatorContext (Scan, InstalledPrograms).

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        Get-BkVendorIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $legalWords = @('the', 'inc', 'incorporated', 'corp', 'corporation', 'co', 'company', 'ltd', 'limited', 'llc', 'gmbh', 'ag', 'sa', 'bv', 'plc', 'pty', 'srl', 'kk')    # (anchor J1)
    $vendorKey = {
        param([AllowNull()][string] $Name)
        $words = @((([string]$Name).ToLowerInvariant() -replace '[^a-z0-9 ]', ' ') -split '\s+' | Where-Object { $_ -and $legalWords -notcontains $_ })
        if ($words.Count -gt 0) { $words[0] }                               # (anchor J2)
    }

    $file = $Card.File
    $origin = $Card.Origin

    if ($null -ne $file -and $file.SignatureStatus -eq 'Valid') {
        $signerKey = & $vendorKey $file.Signer
        $companyKey = & $vendorKey $file.Company
        if ($signerKey -and $companyKey -and $signerKey -ne $companyKey) {      # (anchor J4)
            ConvertTo-BkIndicator -Id 'Vendor.SignerMismatch' -Category Malicious -Severity Medium `
                -Reason "Signed by '$($file.Signer)' but claims to be made by '$($file.Company)'."
        }
    }

    $vendor = $null
    if ($null -ne $file) {
        $vendor = if ($file.SignatureStatus -eq 'Valid' -and $file.Signer) { $file.Signer } else { $file.Company }    # (anchor J3)
    }
    $cardKey = & $vendorKey $vendor
    $scan = $Context.Scan
    $isProgram = $null -ne $origin -and $origin.Kind -eq 'Program'

    if ($cardKey -and $cardKey -ne 'microsoft') {                           # (anchor J5)
        $needed = @('Service', 'Startup', 'ScheduledTask')
        $complete = $null -ne $scan -and @($needed | Where-Object { @($scan.Categories) -contains $_ }).Count -eq $needed.Count
        if ($isProgram -and $origin.InstallLocation -and $complete) {
            $found = @{ Service = @(); Startup = @(); ScheduledTask = @() }
            $enabledRows = @(
                @($scan.Services | Where-Object { $null -ne $_ -and $_.StartType -ne 'Disabled' } | ForEach-Object { , @('Service', "service $($_.Name)", $_) })
                @($scan.StartupItems | Where-Object { $null -ne $_ -and $_.IsEnabled -ne $false } | ForEach-Object { , @('Startup', "startup entry $($_.Name)", $_) })
                @($scan.ScheduledTasks | Where-Object { $null -ne $_ -and $_.IsEnabled } | ForEach-Object { , @('ScheduledTask', "task $($_.FullName)", $_) })
            )
            foreach ($row in $enabledRows) {
                $entry = $row[2]
                $files = @(Get-BkProgramFile -Item $entry -NoSearch)                    # (anchor J6)
                foreach ($file in $files) {
                    $inside = $file.StartsWith($Card.Origin.InstallLocation.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)    # (anchor J7)
                    if ($inside) {
                        $found[$row[0]] += @($row[1])
                        break
                    }
                }
            }
            if ($found.Service.Count -gt 0 -and $found.Startup.Count -gt 0 -and $found.ScheduledTask.Count -gt 0) {
                ConvertTo-BkIndicator -Id 'Vendor.BeltAndBraces' -Category Bloat -Severity Low -Detail (($found.Service + $found.Startup + $found.ScheduledTask) -join '; ') `
                    -Reason "$($origin.Name) starts itself three ways: a service, a scheduled task and a startup entry."
            }
        }
    }

    $programs = @($Context.InstalledPrograms | Where-Object { $null -ne $_ })
    if ($isProgram -and $origin.InstallDate -and $programs.Count -gt 0) {
        $installDay = ([datetime]$origin.InstallDate).Date
        $firstDay = ($programs | Where-Object { $_.InstallDate } | ForEach-Object { ([datetime]$_.InstallDate).Date } | Sort-Object | Select-Object -First 1)
        if ($installDay -eq $firstDay) { return }                           # (anchor J9: day one of a new PC)
        $publisherKey = & $vendorKey $origin.Publisher
        if (-not $publisherKey -or $publisherKey -eq 'microsoft') {
            return
        }
        $maxBundled = 3                                                     # (anchor J8)
        $others = @($programs | Where-Object {
                -not $_.IsHidden -and $_.Name -ne $origin.Name -and $_.InstallDate -and ([datetime]$_.InstallDate).Date -eq $installDay -and
                (& $vendorKey $_.Publisher) -and (& $vendorKey $_.Publisher) -ne 'microsoft' -and (& $vendorKey $_.Publisher) -ne $publisherKey
            } | ForEach-Object { $_.Name } | Sort-Object -Unique)
        if ($others.Count -ge 1 -and $others.Count -le $maxBundled) {
            ConvertTo-BkIndicator -Id 'Vendor.Bundled' -Category Pup -Severity Low `
                -Reason "Installed the same day as $($others -join ', '), which may mean it came bundled with them."
        }
    }
}
