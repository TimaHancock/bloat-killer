function Get-BkProcessOwner {
    <#
    .SYNOPSIS
        Tells which account a process runs as (read-only).

    .DESCRIPTION
        Adapter around the Win32_Process CIM method GetOwner, for one process.
        The process is found with Get-BkCimInstance, the module's single CIM
        query point.

        Contract:
          - Owner known      -> "DOMAIN\User" (or "User" when there is no domain).
          - Process gone     -> $null.
          - Windows won't say (GetOwner returns non-zero, for example access
            denied for an elevated process when not run as administrator)
            -> thrown, naming the code.

    .PARAMETER ProcessId
        The process.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        Get-BkProcessOwner -ProcessId 4242
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [int] $ProcessId
    )

    $process = Get-BkCimInstance -ClassName 'Win32_Process' -Filter "ProcessId = $ProcessId"
    if ($null -eq $process) {
        return $null
    }
    $owner = Invoke-CimMethod -InputObject $process -MethodName 'GetOwner' -ErrorAction Stop
    if ([int]$owner.ReturnValue -ne 0) {
        throw "Windows did not give the owner of process $ProcessId (GetOwner returned $($owner.ReturnValue))."
    }
    if ($owner.Domain) {
        return '{0}\{1}' -f $owner.Domain, $owner.User
    }
    [string]$owner.User
}
