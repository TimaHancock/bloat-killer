function Get-BkFileHash {
    <#
    .SYNOPSIS
        Computes a file's SHA-256 without changing anything.

    .DESCRIPTION
        Adapter around Get-FileHash, so tests can fake it. The hash stays on
        this computer: nothing is looked up online (PLAN.md section 0).

        Contract: the SHA-256 as upper-case hex. Errors (missing file, a file
        locked by its program, access denied) are thrown.

    .PARAMETER Path
        The full path of the file.

    .OUTPUTS
        System.String

    .EXAMPLE
        Get-BkFileHash -Path 'C:\Program Files\FakeVendor\FakeUpdater.exe'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}
