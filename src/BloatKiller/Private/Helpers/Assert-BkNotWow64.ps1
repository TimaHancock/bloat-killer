function Assert-BkNotWow64 {
    <#
    .SYNOPSIS
        Stops a command that is running in 32-bit PowerShell on 64-bit Windows.

    .DESCRIPTION
        In 32-bit (x86) PowerShell on 64-bit Windows, Windows redirects
        registry and Program Files lookups, so every path and Uninstall entry
        would be wrong. Commands that read them call this first. Uses
        Test-BkIsWow64.

    .PARAMETER CommandName
        The command being refused, named in the message.

    .OUTPUTS
        None. Throws in 32-bit PowerShell on 64-bit Windows.

    .EXAMPLE
        Assert-BkNotWow64 -CommandName 'Get-BloatInfo'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $CommandName
    )

    if (Test-BkIsWow64) {
        throw ("$CommandName must run in 64-bit PowerShell. This window is 32-bit (x86), where Windows " +
            'redirects registry and Program Files lookups, so the results would show wrong paths. ' +
            'Open "Windows PowerShell" or "PowerShell 7" (not the x86 version) and try again.')
    }
}
