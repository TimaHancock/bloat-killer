function Get-BkReportSection {
    <#
    .SYNOPSIS
        A card's sections for an export or page, each section's text redacted when asked.

    .DESCRIPTION
        The sections come from Get-BkCardSection. With -Redact each
        section's text goes through ConvertTo-BkRedactedText; labels are
        fixed words and are left as they are. Export-BloatInfoCard and
        Show-BloatInfo both get their text here.

    .PARAMETER Card
        A BloatKiller.InfoCard (Get-BloatInfo).

    .PARAMETER Redact
        Take out the details that identify the user and this computer.

    .OUTPUTS
        BloatKiller.CardSection { Label; Text }

    .EXAMPLE
        Get-BkReportSection -Card $card -Redact
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.CardSection')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [switch] $Redact
    )

    foreach ($section in Get-BkCardSection -Card $Card) {
        if ($Redact -and $section.Text) {
            $section.Text = ConvertTo-BkRedactedText -Text $section.Text -Card $Card
        }
        $section
    }
}
