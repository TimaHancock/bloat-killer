function Resolve-BkIndirectString {
    <#
    .SYNOPSIS
        Resolves an indirect string, such as a package resource name, to its text (read-only).

    .DESCRIPTION
        Adapter around the documented Windows API SHLoadIndirectString. A package
        resource is written "@{<PackageFullName>?ms-resource://<Package>/<path>}"
        (ConvertFrom-BkStartupTaskManifest builds that form).

        Contract:
          - Resolved           -> the text.
          - Not an indirect string -> the same text back (as Windows does).
          - Can't be resolved  -> $null.
          - Add-Type blocked   -> thrown.

    .PARAMETER Text
        The indirect string.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        Resolve-BkIndirectString -Text '@{Contoso.Fake_1.0.0.0_x64__8fakepub01?ms-resource://Contoso.Fake/Resources/AppName}'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Text
    )

    Initialize-BkNativeMethod
    $capacity = 1024
    $output = New-Object -TypeName System.Text.StringBuilder -ArgumentList $capacity
    $result = [BloatKiller.NativeMethods]::SHLoadIndirectString($Text, $output, [uint32] $capacity, [IntPtr]::Zero)
    if ($result -ne 0 -or $output.Length -eq 0) {
        return $null
    }
    $output.ToString()
}
