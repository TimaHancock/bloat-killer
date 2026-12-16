function Get-BkShortcut {
    <#
    .SYNOPSIS
        Reads a shortcut (.lnk) file's target and arguments without changing it.

    .DESCRIPTION
        Adapter around the Windows Script Host shortcut object (WScript.Shell).
        CreateShortcut only loads the file; nothing is written because Save()
        is never called. Values come back exactly as stored (empty strings
        included).

        Throws when the file is missing, is not a .lnk file, or can't be read,
        including when company policy blocks the WScript.Shell object.

    .PARAMETER Path
        Full path of the .lnk file.

    .OUTPUTS
        BloatKiller.Shortcut (TargetPath, Arguments)

    .EXAMPLE
        Get-BkShortcut -Path 'C:\Users\Fake\Desktop\Fake.lnk'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Shortcut')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    if (-not $Path.EndsWith('.lnk', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Not a shortcut (.lnk) file: $Path"
    }
    # CreateShortcut on a missing path returns an empty shortcut instead of failing.
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Shortcut not found: $Path"
    }

    $shell = New-Object -ComObject 'WScript.Shell'
    $shortcut = $null
    try {
        $shortcut = $shell.CreateShortcut($Path)
        [pscustomobject]@{
            PSTypeName = 'BloatKiller.Shortcut'
            TargetPath = $shortcut.TargetPath
            Arguments  = $shortcut.Arguments
        }
    } finally {
        if ($null -ne $shortcut) {
            [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut)
        }
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}
