function ConvertTo-BkIndicator {
    <#
    .SYNOPSIS
        Builds one indicator, the single shape every indicator family returns.

    .DESCRIPTION
        Checks its inputs and returns a BloatKiller.Indicator. Category and
        Severity may be given in any case; they come back in the spelling
        below. The Reason may hold paths: they are redacted when the card is
        rendered, not here.

    .PARAMETER Id
        "<Family>.<Name>", PascalCase parts, for example Location.Temp.

    .PARAMETER Category
        Malicious, Pup or Bloat.

    .PARAMETER Severity
        Low, Medium or High.

    .PARAMETER Reason
        Plain English for the card. Trimmed; not empty.

    .PARAMETER Detail
        Optional text. Blank becomes $null.

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Medium -Reason 'Runs from a Temp folder.'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidatePattern('(?-i)^[A-Z][A-Za-z0-9]*\.[A-Z][A-Za-z0-9]*\z')]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Malicious', 'Pup', 'Bloat')]
        [string] $Category,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Low', 'Medium', 'High')]
        [string] $Severity,

        [Parameter(Mandatory = $true)]
        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
        [string] $Reason,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Detail
    )

    # ValidateSet ignores case and keeps the caller's spelling; return the set's.
    $categoryName = @('Malicious', 'Pup', 'Bloat') | Where-Object { $_ -eq $Category }
    $severityName = @('Low', 'Medium', 'High') | Where-Object { $_ -eq $Severity }

    [pscustomobject]@{
        PSTypeName = 'BloatKiller.Indicator'
        Id         = $Id
        Category   = $categoryName
        Severity   = $severityName
        Reason     = $Reason.Trim()
        Detail     = ConvertTo-BkTextOrNull $Detail
    }
}
