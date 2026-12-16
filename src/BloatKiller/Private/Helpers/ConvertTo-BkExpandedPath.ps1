function ConvertTo-BkExpandedPath {
    <#
    .SYNOPSIS
        Normalises a stored file path: strips quotes, resolves \??\ and \SystemRoot\, expands %VARIABLES%.

    .DESCRIPTION
        No file system or registry access; %VARIABLES% are expanded from the
        current process environment. It does not
        split on spaces, so it is the right tool for values that are a plain path
        (such as ServiceDll). For command lines use Split-BkCommandLine, which
        calls this for the path it extracts.

        Null, empty, whitespace or quotes-only input returns $null.

    .PARAMETER Path
        The stored path.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        ConvertTo-BkExpandedPath '%SystemRoot%\System32\fake.dll'

        C:\Windows\System32\fake.dll
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Path
    )

    $text = $Path.Trim().Trim('"').Trim()
    if ($text.Length -eq 0) {
        return $null
    }

    # Kernel-style prefixes some services use.
    if ($text.StartsWith('\??\')) {
        $text = $text.Substring(4)
    }
    if ($text -match '^\\SystemRoot\\') {
        $text = '%SystemRoot%' + $text.Substring('\SystemRoot'.Length)
    }

    return [Environment]::ExpandEnvironmentVariables($text)
}
