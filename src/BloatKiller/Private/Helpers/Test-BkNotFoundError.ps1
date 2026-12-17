function Test-BkNotFoundError {
    <#
    .SYNOPSIS
        Tells whether an error is a CIM cmdlet's own "nothing matched" error.

    .DESCRIPTION
        Windows' CIM-based cmdlets (Get-NetTCPConnection, Get-ScheduledTaskInfo
        and others built the same way) report "no object matched" as an error
        whose ID starts with CmdletizationQuery_NotFound (for example
        CmdletizationQuery_NotFound_OwningProcess,Get-NetTCPConnection). For
        an adapter that means "none", not a failure.

        The error ID is checked, not only the category: a missing command is
        ObjectNotFound too, and must not read as "none".

    .PARAMETER ErrorRecord
        The error, as $_ in a catch block.

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        try { Get-ScheduledTaskInfo -TaskPath '\' -TaskName 'FakeTask' -ErrorAction Stop } catch { Test-BkNotFoundError -ErrorRecord $_ }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    $ErrorRecord.FullyQualifiedErrorId -like 'CmdletizationQuery_NotFound*'
}
