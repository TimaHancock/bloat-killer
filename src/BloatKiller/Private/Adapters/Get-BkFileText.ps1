function Get-BkFileText {
    <#
    .SYNOPSIS
        Reads a text file without changing anything.

    .DESCRIPTION
        Adapter around [IO.File]::ReadAllText, the way collectors read a file
        (for example a package manifest), so tests can fake it.

        Contract:
          - File exists                    -> its text.
          - File or folder does not exist  -> $null.
          - Any other failure (for example access denied) -> the error is thrown,
            so callers can tell "missing" from "unreadable".

    .PARAMETER Path
        The file to read.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        Get-BkFileText -Path 'C:\Program Files\WindowsApps\Contoso.Fake_1.0.0.0_x64__8fakepub01\AppxManifest.xml'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    try {
        [System.IO.File]::ReadAllText($Path)
    } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        $null
    }
}
