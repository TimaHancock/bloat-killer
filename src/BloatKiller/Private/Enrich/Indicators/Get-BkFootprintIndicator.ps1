function Get-BkFootprintIndicator {
    <#
    .SYNOPSIS
        Finds a file that appeared recently or has no version details, and that no installed program owns.

    .DESCRIPTION
        An indicator family (PLAN.md section 4.3). Both checks need "no
        installed owner" (Card.Origin is $null), so nothing is returned when
        Context.InstalledPrograms is empty (the owner list was not read), when
        there is no file, or when the file is missing. Footprint.Recent: created
        less than 7 days before Context.Now (a later date counts too).
        Footprint.Hidden: Description, Product, Company and Version are all
        empty. "No window" is not checked: nothing collected says it.

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context; InstalledPrograms and Now are read.

    .OUTPUTS
        BloatKiller.Indicator, zero or more, at most one per Id.

    .EXAMPLE
        Get-BkFootprintIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $file = $Card.File
    if ($null -eq $file -or $file.Exists -ne $true -or $null -ne $Card.Origin) { return }
    if (@($Context.InstalledPrograms).Count -eq 0) { return }

    $recentDays = 7
    if ($null -ne $file.CreatedAt) {
        $age = $Context.Now - $file.CreatedAt
        if ($age.TotalDays -lt $recentDays) {
            ConvertTo-BkIndicator -Id 'Footprint.Recent' -Category Malicious -Severity Medium -Reason "The file appeared in the last $recentDays days and no installed program owns it." -Detail ('Created {0:yyyy-MM-dd HH:mm}' -f $file.CreatedAt)
        }
    }

    $noVersionInfo = $null -eq $file.Description -and $null -eq $file.Product -and $null -eq $file.Company -and $null -eq $file.Version
    if ($noVersionInfo) {
        ConvertTo-BkIndicator -Id 'Footprint.Hidden' -Category Malicious -Severity Medium -Reason 'No version details and no installed program owns it.'
    }
}
