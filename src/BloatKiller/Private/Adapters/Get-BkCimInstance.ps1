function Get-BkCimInstance {
    <#
    .SYNOPSIS
        Runs a read-only CIM (WMI) query. The single place BloatKiller queries CIM.

    .DESCRIPTION
        Adapter around Get-CimInstance. Collectors call this instead of
        Get-CimInstance so that:
          - tests can mock one function for every CIM query, and
          - every CIM class the tool reads can be found by searching for
            Get-BkCimInstance.

        Errors are always terminating (-ErrorAction Stop) so a failed query is
        never mistaken for "no results". CIM method calls (such as GetOwner in
        Get-BkProcessOwner) live in their own adapters.

    .PARAMETER ClassName
        The CIM class to query, for example Win32_Process.

    .PARAMETER Property
        Only fetch these properties. Fewer properties means a faster query.

    .PARAMETER Filter
        Optional WQL filter, for example "Name = 'svchost.exe'".

    .PARAMETER Namespace
        Optional CIM namespace, for example Root/Microsoft/Windows/TaskScheduler.
        When omitted, Get-CimInstance uses its default (root/cimv2).

    .OUTPUTS
        Microsoft.Management.Infrastructure.CimInstance

    .EXAMPLE
        Get-BkCimInstance -ClassName Win32_Process -Property ProcessId, Name
    #>
    [CmdletBinding()]
    [OutputType('Microsoft.Management.Infrastructure.CimInstance')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $ClassName,

        [string[]] $Property,

        [string] $Filter,

        [string] $Namespace
    )

    # Build the arguments as a hashtable and "splat" them (@params) so optional
    # parameters are passed only when the caller supplied them.
    $params = @{
        ClassName   = $ClassName
        ErrorAction = 'Stop'
    }
    if ($PSBoundParameters.ContainsKey('Property')) {
        $params['Property'] = $Property
    }
    if ($PSBoundParameters.ContainsKey('Filter')) {
        $params['Filter'] = $Filter
    }
    if ($PSBoundParameters.ContainsKey('Namespace')) {
        $params['Namespace'] = $Namespace
    }

    Get-CimInstance @params
}
