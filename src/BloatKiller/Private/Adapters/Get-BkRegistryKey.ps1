function Get-BkRegistryKey {
    <#
    .SYNOPSIS
        Reads one registry key (its values and subkey names) without changing anything.

    .DESCRIPTION
        Adapter around Get-Item on a registry path. Returns plain data rather
        than a live RegistryKey, so tests can fake it with JSON.

        Contract:
          - Key exists        -> object with Path, Values (hashtable) and SubKeyNames.
          - Key does not exist -> $null.
          - Any other failure (for example access denied) -> the error is thrown,
            so callers can tell "missing" from "unreadable".

        Collectors normally call Read-BkRegistryKey, which skips and logs an
        unreadable key; call this directly only to tell the two apart.

        REG_EXPAND_SZ values come back expanded and REG_MULTI_SZ values as
        string arrays (standard .NET behaviour). The key is opened for
        reading only.

    .PARAMETER Path
        A PowerShell registry path, for example
        HKLM:\SYSTEM\CurrentControlSet\Services\Spooler.

    .OUTPUTS
        BloatKiller.RegistryKey, or $null.

    .EXAMPLE
        (Get-BkRegistryKey 'HKLM:\SYSTEM\CurrentControlSet\Services\Spooler').Values['Start']
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.RegistryKey')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    } catch [System.Management.Automation.ItemNotFoundException] {
        return $null
    }

    try {
        $values = @{}
        foreach ($name in $key.GetValueNames()) {
            $values[$name] = $key.GetValue($name)
        }

        [pscustomobject]@{
            PSTypeName  = 'BloatKiller.RegistryKey'
            Path        = $Path
            Values      = $values
            SubKeyNames = @($key.GetSubKeyNames())
        }
    } finally {
        $key.Close()
    }
}
