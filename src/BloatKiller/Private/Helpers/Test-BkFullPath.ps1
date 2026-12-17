function Test-BkFullPath {
    <#
    .SYNOPSIS
        Tells whether a path is full (C:\... or \\server\...), as opposed to a bare name or a relative path.

    .DESCRIPTION
        Expects a path already cleaned by ConvertTo-BkWindowsPath ('\' only).
        "C:x.exe" (relative to the current folder on drive C) is not full.
        No system access.

    .PARAMETER Path
        The path, or $null ($null is not full).

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkFullPath 'C:\Program Files\FakeVendor\app.exe'

        True
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Path
    )

    $Path -match '^[A-Za-z]:\\' -or $Path -match '^\\\\[^\\]'
}
