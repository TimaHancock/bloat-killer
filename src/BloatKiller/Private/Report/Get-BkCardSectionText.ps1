function Get-BkCardSectionText {
    <#
    .SYNOPSIS
        The text of one section of a context card, for the console view.

    .DESCRIPTION
        The card view (BloatKiller.Format.ps1xml) has one line per section;
        each line calls this with its label. The text comes from
        Get-BkCardSection, so the view and the export always agree.

        The view asks for all 17 sections of one card in turn. Rendering the
        card once per section cost about 200 ms a card, so the sections are
        kept between calls: 'Kind', the view's first line, renders afresh;
        the next labels reuse it while the card is the same object. A card
        changed after it was shown is rendered afresh the next time.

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

    $cache = Get-Variable -Name CardSectionCache -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($Label -eq 'Kind' -or -not $cache -or -not [object]::ReferenceEquals($cache.Card, $Card)) {
        $cache = @{ Card = $Card; Sections = @(Get-BkCardSection -Card $Card) }
        $script:CardSectionCache = $cache
    }
    ($cache.Sections | Where-Object { $_.Label -eq $Label }).Text
}
