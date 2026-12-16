function ConvertTo-BkTextOrNull {
    <#
    .SYNOPSIS
        Trims text, and turns empty or blank text into $null.

    .DESCRIPTION
        Windows often stores "no value" as an empty string (task arguments,
        version resource fields). Callers report $null for those, so "not set"
        looks the same everywhere.

    .PARAMETER Text
        The text, or $null.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        ConvertTo-BkTextOrNull '  Fake Vendor  '

        Fake Vendor
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $null
    }
    $Text.Trim()
}
