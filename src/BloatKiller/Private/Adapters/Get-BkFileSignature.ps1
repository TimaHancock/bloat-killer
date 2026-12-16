function Get-BkFileSignature {
    <#
    .SYNOPSIS
        Checks a file's digital signature without changing anything.

    .DESCRIPTION
        Adapter around Get-AuthenticodeSignature, so tests can fake it. Works
        offline: Windows checks the signature and catalog files locally.

        Contract: { Status; StatusMessage; SignatureType; IsOSBinary;
        SignerName; SignerSubject; IssuerName; TimeStamperName }. Status is
        Windows' name (Valid, NotSigned, HashMismatch, NotTrusted, ...).
        SignatureType (Authenticode or Catalog) and IsOSBinary are $null where
        this PowerShell doesn't report them. The names are the certificates'
        simple names as Windows reads them (X509Certificate2.GetNameInfo), not
        parsed from the subject text, which a crafted certificate can make
        misleading. Certificate fields are $null when there is no such
        certificate. Errors (missing file, access denied) are thrown.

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
    $simpleName = [System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName
    $signer = $signature.SignerCertificate
    $timeStamper = $signature.TimeStamperCertificate
    $type = & $optional 'SignatureType'
    $isOSBinary = & $optional 'IsOSBinary'
    [pscustomobject]@{
        PSTypeName         = 'BloatKiller.FileSignature'
        Status             = [string]$signature.Status
        StatusMessage      = $signature.StatusMessage
        SignatureType      = if ($null -ne $type) { [string]$type } else { $null }
        IsOSBinary         = if ($null -ne $isOSBinary) { [bool]$isOSBinary } else { $null }
        SignerName         = if ($signer) { $signer.GetNameInfo($simpleName, $false) } else { $null }
        SignerSubject      = if ($signer) { $signer.Subject } else { $null }
        IssuerName         = if ($signer) { $signer.GetNameInfo($simpleName, $true) } else { $null }
        TimeStamperName    = if ($timeStamper) { $timeStamper.GetNameInfo($simpleName, $false) } else { $null }
    }
}
