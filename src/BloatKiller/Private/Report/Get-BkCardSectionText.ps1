function Get-BkCardSectionText {
    <#
    .SYNOPSIS
        The text of one section of a context card, for the console view.

    .DESCRIPTION
        The card view (BloatKiller.Format.ps1xml) has one line per section;
        each line calls this with its label. The text comes from
        Get-BkCardSection, so the view and the export always agree.

    .PARAMETER Card
        A BloatKiller.InfoCard (Get-BloatInfo).

    .PARAMETER Label
        The section's label, as Get-BkCardSection gives it.

    .OUTPUTS
        System.String

    .EXAMPLE
        Get-BkCardSectionText -Card $card -Label 'Signature'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [string] $Label
    )

    (Get-BkCardSection -Card $Card | Where-Object { $_.Label -eq $Label }).Text
}
