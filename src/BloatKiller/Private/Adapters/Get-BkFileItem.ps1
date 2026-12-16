function Get-BkFileItem {
    <#
    .SYNOPSIS
        Reads a file's size, dates and version resource without changing anything.

    .DESCRIPTION
        Adapter around [IO.FileInfo] and [Diagnostics.FileVersionInfo] (the
        Details tab of a file's Properties in Explorer), so tests can fake it.
        No wildcards: '[' and ']' in a path are ordinary characters.

        Contract:
          - A file there          -> { FullName; Length; CreationTime;
            LastWriteTime; FileDescription; ProductName; CompanyName;
            FileVersion; ProductVersion; OriginalFilename }. Version fields
            are text as stored, often empty.
          - No file there (missing, or a folder) -> $null.
          - Any other failure (for example access denied) -> thrown.

    .PARAMETER Path
        The full path of the file.

    .OUTPUTS
        BloatKiller.FileItem, or $null.

    .EXAMPLE
        Get-BkFileItem -Path 'C:\Program Files\FakeVendor\FakeUpdater.exe'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.FileItem')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    # GetAttributes, not FileInfo.Exists: Exists says "no" for any error
    # (access denied, a path too long), which would hide an unreadable file.
    try {
        $attributes = [System.IO.File]::GetAttributes($Path)
    } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return $null
    }
    if ($attributes -band [System.IO.FileAttributes]::Directory) {
        return $null
    }
    $file = New-Object -TypeName System.IO.FileInfo -ArgumentList $Path
    $version = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($file.FullName)
    [pscustomobject]@{
        PSTypeName       = 'BloatKiller.FileItem'
        FullName         = $file.FullName
        Length           = $file.Length
        CreationTime     = $file.CreationTime
        LastWriteTime    = $file.LastWriteTime
        FileDescription  = $version.FileDescription
        ProductName      = $version.ProductName
        CompanyName      = $version.CompanyName
        FileVersion      = $version.FileVersion
        ProductVersion   = $version.ProductVersion
        OriginalFilename = $version.OriginalFilename
    }
}
