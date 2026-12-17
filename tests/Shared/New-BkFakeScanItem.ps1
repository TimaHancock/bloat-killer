<#
    Shared test helper (dot-source it in BeforeAll). Not a test file itself.
#>

function New-BkFakeScanItem {
    <#
    .SYNOPSIS
        Builds a made-up scan row (process, service, startup entry, task) with only the fields a test needs.

    .EXAMPLE
        New-BkFakeScanItem 'BloatKiller.Process' @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe' }
    #>
    param(
        [Parameter(Mandatory = $true)] [string] $TypeName,
        [Parameter(Mandatory = $true)] [hashtable] $Fields
    )
    $copy = @{} + $Fields
    $copy['PSTypeName'] = $TypeName
    [pscustomobject]$copy
}
