function ConvertTo-BkWindowsPath {
    <#
    .SYNOPSIS
        Cleans up a stored path (quotes, %VARIABLES%, \??\) and reads '/' as '\'.

    .DESCRIPTION
        ConvertTo-BkExpandedPath, then every '/' becomes '\' (Windows accepts
        both). Use it before comparing paths or splitting off folders, so
        "C:/x" and "C:\x" are the same. No system access; variables come from
        this process's environment. Empty input returns $null.

    .PARAMETER Path
        The stored path.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        ConvertTo-BkWindowsPath '"%ProgramFiles%/FakeVendor/app.exe"'

        C:\Program Files\FakeVendor\app.exe
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Path
    )

    $clean = ConvertTo-BkExpandedPath -Path $Path
    if ($null -ne $clean) {
        $clean.Replace('/', '\')
    }
}
