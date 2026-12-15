function Get-BloatEnvironment {
    <#
    .SYNOPSIS
        Shows the BloatKiller version, the PowerShell version and whether the session is elevated.

    .DESCRIPTION
        A harmless, read-only command that confirms the module is loaded and
        reports the environment it is running in. It does not look at
        processes, services, startup items or scheduled tasks.

        Later commands use IsElevated to refuse machine-wide changes when the
        session is not running as Administrator.

    .OUTPUTS
        BloatKiller.Environment (a PSCustomObject with ModuleVersion, PSVersion,
        PSEdition and IsElevated).

    .EXAMPLE
        Get-BloatEnvironment

        ModuleVersion PSVersion PSEdition IsElevated
        ------------- --------- --------- ----------
        0.1.0         7.5.1     Core           False

    .EXAMPLE
        if (-not (Get-BloatEnvironment).IsElevated) { Write-Warning 'Run as administrator.' }

        Uses the result in a script.
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Environment')]
    param()

    # The module object this function belongs to; its Version comes from the manifest.
    $module = $MyInvocation.MyCommand.Module

    # PSTypeName is not a property: it tags the object with a type name so that
    # later PRs can attach default formatting to it.
    [pscustomobject]@{
        PSTypeName    = 'BloatKiller.Environment'
        ModuleVersion = $module.Version
        PSVersion     = $PSVersionTable.PSVersion
        PSEdition     = $PSVersionTable.PSEdition
        IsElevated    = Test-BkIsElevated
    }
}
