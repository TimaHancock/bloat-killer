function Test-BkIsWow64 {
    <#
    .SYNOPSIS
        Returns $true when PowerShell runs as a 32-bit process on 64-bit Windows.

    .DESCRIPTION
        Adapter around two .NET Environment properties, so tests can mock it.

        In a 32-bit process on 64-bit Windows ("WOW64"), Windows silently
        redirects registry reads under HKLM\SOFTWARE and expands
        %ProgramFiles% to "Program Files (x86)". Collectors would then report
        the wrong keys and paths, so Invoke-BloatScan refuses to run.

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkIsWow64

        False in a normal (64-bit) PowerShell window; True in "Windows PowerShell (x86)".
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return [Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess
}
