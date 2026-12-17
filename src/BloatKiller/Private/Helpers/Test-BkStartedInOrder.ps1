function Test-BkStartedInOrder {
    <#
    .SYNOPSIS
        Tells whether one process could have started another: it started at or before it.

    .DESCRIPTION
        Windows reuses process IDs. A process whose parent ID points at a
        process that started later can't be its child: its real parent
        exited and the ID went to someone else. Used wherever the module
        links parents and children (the process collector's ChildCount and
        Get-BkLineage), so both agree.

        An unknown start time ($null, for example access denied) on either
        side gives $true: the link is trusted.

    .PARAMETER Earlier
        The start time of the possible parent, or $null.

    .PARAMETER Later
        The start time of the possible child, or $null.

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkStartedInOrder -Earlier $parent.StartTime -Later $child.StartTime
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [Nullable[datetime]] $Earlier,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [Nullable[datetime]] $Later
    )

    $null -eq $Earlier -or $null -eq $Later -or $Earlier -le $Later
}
