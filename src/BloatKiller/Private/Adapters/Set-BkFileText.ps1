function Set-BkFileText {
    <#
    .SYNOPSIS
        Writes text to a file (UTF-8), replacing what was there.

    .DESCRIPTION
        Adapter around [IO.File]::WriteAllText: the one place the module
        writes a file (Export-BloatInfoCard -Path, Show-BloatInfo's page), so
        tests can fake it.
        The path is resolved against the current PowerShell location, as
        Set-Content would. Errors (folder missing, access denied) are thrown.

    .PARAMETER Path
        The file to write.

    .PARAMETER Text
        The text.

    .OUTPUTS
        None.

    .EXAMPLE
        Set-BkFileText -Path .\card.txt -Text $text
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Text
    )

    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ($PSCmdlet.ShouldProcess($full, 'Write text file')) {
        [System.IO.File]::WriteAllText($full, $Text, [System.Text.UTF8Encoding]::new($false))
    }
}
