function ConvertFrom-BkStartupApprovedValue {
    <#
    .SYNOPSIS
        Decodes a StartupApproved registry value into IsEnabled and DisabledAt.

    .DESCRIPTION
        No system access. Task Manager disables a startup entry by writing a
        12-byte value with the entry's name under a StartupApproved key. There
        is no official specification; this is the observed format:

          byte 0      even (02, 06) = enabled, odd (03) = disabled
          bytes 1-3   unused
          bytes 4-11  when disabled: the time it was disabled (FILETIME)

        No value at all means enabled. Phase 4 writes the same format.

    .PARAMETER Data
        The raw value. Null or empty means there is no flag.

    .OUTPUTS
        BloatKiller.StartupFlag (IsEnabled: bool; DisabledAt: local datetime or $null)

    .EXAMPLE
        ConvertFrom-BkStartupApprovedValue -Data ([byte[]](3,0,0,0, 0,0x1C,0xAA,0xF9,0x5D,0xA9,0xDC,1))

        IsEnabled is $false and DisabledAt is 1 March 2026, 09:30 UTC in local time.
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.StartupFlag')]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [byte[]] $Data
    )

    $isEnabled = $true
    $disabledAt = $null

    if ($null -ne $Data -and $Data.Length -gt 0) {
        $isEnabled = ($Data[0] % 2) -eq 0

        if (-not $isEnabled -and $Data.Length -ge 12) {
            $fileTime = [BitConverter]::ToInt64($Data, 4)
            if ($fileTime -gt 0) {
                try {
                    $disabledAt = [DateTime]::FromFileTime($fileTime)
                } catch [System.ArgumentOutOfRangeException] {
                    # Not a valid time: leave DisabledAt empty rather than fail the scan.
                    $disabledAt = $null
                }
            }
        }
    }

    [pscustomobject]@{
        PSTypeName = 'BloatKiller.StartupFlag'
        IsEnabled  = $isEnabled
        DisabledAt = $disabledAt
    }
}
