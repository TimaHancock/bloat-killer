<#
    Shared test helper (dot-source it in BeforeAll). Not a test file itself.
#>

function New-BkFakeErrorRecord {
    <#
    .SYNOPSIS
        Builds a made-up error record, as a faked cmdlet would raise it.

    .DESCRIPTION
        With -ErrorAction Stop an error ends the call, so fakes throw the
        record this returns. Category and error ID are what adapters check.

    .EXAMPLE
        Mock Get-ScheduledTaskInfo { throw (New-BkFakeErrorRecord 'ObjectNotFound' 'HRESULT 0x80070002,Get-ScheduledTaskInfo') }
    #>
    param(
        [Parameter(Mandatory = $true)] [string] $Category,
        [Parameter(Mandatory = $true)] [string] $ErrorId,
        [string] $Message = 'Fake error'
    )
    [System.Management.Automation.ErrorRecord]::new(
        [System.Exception]::new($Message), $ErrorId, [System.Management.Automation.ErrorCategory]$Category, $null)
}
