<#
    Shared test helper (dot-source it in BeforeAll, after New-BkFakeScanItem.ps1). Not a test file itself.
#>

function New-BkFakeTask {
    <#
    .SYNOPSIS
        Builds a made-up scheduled task row with one Exec action per program path.

    .EXAMPLE
        New-BkFakeTask 'FakeUpdate' @('C:\Program Files\FakeVendor\update.exe')

        \FakeVendor\FakeUpdate, running update.exe.
    #>
    param(
        [Parameter(Mandatory = $true)] [string] $Name,
        [AllowEmptyCollection()] [string[]] $Path = @(),
        [string] $Folder = '\FakeVendor\'
    )
    New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{
        Name = $Name; Path = $Folder; FullName = "$Folder$Name"; State = 'Ready'; Triggers = @()
        Actions = @($Path | ForEach-Object { [pscustomobject]@{ Type = 'Exec'; ExecutablePath = $_; Command = $_ } })
    }
}
