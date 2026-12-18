<#
    Shared test helper (dot-source it in BeforeAll, after New-BkFakeRuleSet.ps1). Not a test file itself.
#>

function New-BkFakeContext {
    <#
    .SYNOPSIS
        Builds a made-up BloatKiller.IndicatorContext: what the indicator families read.

    .DESCRIPTION
        Defaults: the default fake rule set, an empty scan (every category
        requested, every list empty, elevated), no installed programs,
        Detections $null (not read) and a fixed Now (2026-01-15 10:00).
        Pass any parameter to replace that part.

    .EXAMPLE
        New-BkFakeContext -Detections @()
    #>
    [CmdletBinding()]
    param(
        $Rules = (New-BkFakeRuleSet),
        $Scan = [pscustomobject]@{
            PSTypeName     = 'BloatKiller.ScanResult'
            StartedAt      = [datetime]'2026-01-15 10:00'
            Duration       = [timespan]::Zero
            ComputerName   = 'FAKEPC'
            IsElevated     = $true
            Categories     = [string[]]@('Process', 'Service', 'Startup', 'ScheduledTask')
            Processes      = @()
            Services       = @()
            StartupItems   = @()
            ScheduledTasks = @()
            Errors         = @()
        },
        [object[]] $InstalledPrograms = @(),
        [AllowNull()] $Detections = $null,
        [datetime] $Now = [datetime]'2026-01-15 10:00'
    )

    [pscustomobject]@{
        PSTypeName        = 'BloatKiller.IndicatorContext'
        Rules             = $Rules
        Scan              = $Scan
        InstalledPrograms = $InstalledPrograms
        Detections        = $Detections
        Now               = $Now
    }
}
