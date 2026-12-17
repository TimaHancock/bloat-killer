#
# Module manifest for BloatKiller.
#
# PowerShell reads this data file (it is NOT executed as a script) to learn the
# module's version, requirements and which commands it makes public.
#
@{
    # The script that is loaded when the module is imported.
    RootModule           = 'BloatKiller.psm1'

    # Semantic version: MAJOR.MINOR.PATCH. Bumped in each PR that changes behaviour.
    ModuleVersion        = '0.15.0'

    # Unique, permanent ID for this module. Never change it.
    GUID                 = '1cd96e4a-1840-4893-b9f2-f26c6f59a728'

    Author               = 'Bloat Killer project'
    Description          = 'Finds, explains and safely disables resource-wasting processes, services, startup items and scheduled tasks.'

    # Refuse to load on anything older than Windows PowerShell 5.1.
    PowerShellVersion    = '5.1'

    # Desktop = Windows PowerShell 5.1, Core = PowerShell 7.
    CompatiblePSEditions = @('Desktop', 'Core')

    # Explicit export list (no wildcards). Every new public command is added here,
    # which makes the change easy to spot in review.
    FunctionsToExport    = @(
        'Export-BloatInfoCard'
        'Get-BloatEnvironment'
        'Get-BloatInfo'
        'Invoke-BloatScan'
        'Show-BloatInfo'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    # How BloatKiller objects are displayed (a summary view for scan results).
    FormatsToProcess     = @('BloatKiller.Format.ps1xml')

    PrivateData          = @{
        PSData = @{
            Tags = @('Windows', 'Performance', 'Bloatware', 'Startup', 'Services')
        }
    }
}
