function Test-BkIsElevated {
    <#
    .SYNOPSIS
        Returns $true when the current PowerShell session is running elevated (as Administrator).

    .DESCRIPTION
        Adapter around the .NET WindowsPrincipal API.

        It is a separate function only so tests can replace it with Pester's Mock.
        Pester cannot mock a .NET static call such as
        [WindowsIdentity]::GetCurrent(), but it can mock a PowerShell function.
        Every system call in BloatKiller follows this adapter pattern.

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkIsElevated

        Returns True in a "Run as administrator" window, otherwise False.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # The identity (user + group memberships) attached to this PowerShell process.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    # A principal lets us ask role questions about that identity.
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)

    # Under UAC, an admin user in a normal window has a filtered token, so this
    # returns False until the window is elevated.
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
