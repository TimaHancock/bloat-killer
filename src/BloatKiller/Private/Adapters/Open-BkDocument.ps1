function Open-BkDocument {
    <#
    .SYNOPSIS
        Opens a file with its default program (an HTML page in the browser).

    .DESCRIPTION
        Adapter around Invoke-Item, so tests can fake it. Errors (no
        program for the file type) are thrown.

    .PARAMETER Path
        The full path of the file.

    .OUTPUTS
        None.

    .EXAMPLE
        Open-BkDocument -Path $page
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    Invoke-Item -LiteralPath $Path -ErrorAction Stop
}
