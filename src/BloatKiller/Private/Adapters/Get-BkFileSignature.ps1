function Get-BkFileSignature {
    <#
    .SYNOPSIS
        Checks a file's digital signature without changing anything.

    .DESCRIPTION
        Adapter around Get-AuthenticodeSignature, so tests can fake it. Works
        offline: Windows checks the signature and catalog files locally.

        Contract: { Status; StatusMessage; SignatureType; IsOSBinary;
        SignerSubject; IssuerSubject; TimeStamperSubject }. Status is Windows'
        name (Valid, NotSigned, HashMismatch, NotTrusted, ...). SignatureType
        (Authenticode or Catalog) and IsOSBinary are $null where this
        PowerShell doesn't report them; the subjects are $null when there is
        no such certificate. Errors (missing file, access denied) are thrown.

    .PARAMETER Path
        The full path of the file.

    .OUTPUTS
        BloatKiller.FileSignature

    .EXAMPLE
        Get-BkFileSignature -Path 'C:\Program Files\FakeVendor\FakeUpdater.exe'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.FileSignature')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    $optional = {
        param([string] $Name)
        $property = $signature.PSObject.Properties[$Name]
        if ($null -eq $property -or $null -eq $property.Value) {
            return $null
        }
        $property.Value
    }
    $type = & $optional 'SignatureType'
    $isOSBinary = & $optional 'IsOSBinary'
    [pscustomobject]@{
        PSTypeName         = 'BloatKiller.FileSignature'
        Status             = [string]$signature.Status
        StatusMessage      = $signature.StatusMessage
        SignatureType      = if ($null -ne $type) { [string]$type } else { $null }
        IsOSBinary         = if ($null -ne $isOSBinary) { [bool]$isOSBinary } else { $null }
        SignerSubject      = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { $null }
        IssuerSubject      = if ($signature.SignerCertificate) { $signature.SignerCertificate.Issuer } else { $null }
        TimeStamperSubject = if ($signature.TimeStamperCertificate) { $signature.TimeStamperCertificate.Subject } else { $null }
    }
}
