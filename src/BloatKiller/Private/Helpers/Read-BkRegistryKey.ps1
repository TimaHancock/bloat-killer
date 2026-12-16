function Read-BkRegistryKey {
    <#
    .SYNOPSIS
        Reads a registry key; if it can't be read, logs why and returns nothing.

    .DESCRIPTION
        The collectors' one way to read a registry key when a failure should
        only skip that key, never stop the scan.

          - Key exists     -> the BloatKiller.RegistryKey from Get-BkRegistryKey.
          - Key missing    -> $null.
          - Key unreadable -> $null, and a Write-Verbose naming the key and the reason.

        Call Get-BkRegistryKey directly only when an unreadable key must be
        told apart from a missing one (the startup collector's enabled flags).

    .PARAMETER Path
        The registry path, as Get-BkRegistryKey takes it.

    .OUTPUTS
        BloatKiller.RegistryKey, or $null.

    .EXAMPLE
        (Read-BkRegistryKey 'HKLM:\SYSTEM\CurrentControlSet\Services\FakeSvc').Values['Start']
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.RegistryKey')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    try {
        Get-BkRegistryKey -Path $Path
    } catch {
        Write-Verbose "Could not read registry key '$Path': $($_.Exception.Message)"
        $null
    }
}
