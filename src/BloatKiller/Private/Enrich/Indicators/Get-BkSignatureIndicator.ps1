function Get-BkSignatureIndicator {
    <#
    .SYNOPSIS
        Finds signature problems on the card's file: unsigned, changed, not trusted, unverifiable, or a name that does not match the original.

    .DESCRIPTION
        An indicator family (PLAN.md section 4.3). It reads only Card.File and
        gives nothing when there is no file (a host program), the file is
        missing, or the signature was not read. A Valid signature, Authenticode
        or Catalog, is fine. A file name that differs from the original name in
        its version info gives Signature.NameMismatch: Low when the signature
        is Valid (a vendor renaming its own file), Medium otherwise. Case and a
        trailing .mui are ignored.

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context. Not read here: every family takes it so
        Get-BkIndicators calls them alike.

    .OUTPUTS
        BloatKiller.Indicator, zero or more, at most one per Id.

    .EXAMPLE
        Get-BkSignatureIndicator -Card $card -Context $context
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike.')]
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $file = $Card.File
    if ($null -eq $file -or $file.Exists -ne $true -or $null -eq $file.SignatureStatus) { return }

    $status = $file.SignatureStatus
    if ($status -ne 'Valid') {
        $byStatus = @{
            NotSigned    = @{ Id = 'Signature.Unsigned'; Severity = 'Medium' }
            HashMismatch = @{ Id = 'Signature.Invalid'; Severity = 'High' }
            NotTrusted   = @{ Id = 'Signature.NotTrusted'; Severity = 'Medium' }
        }
        $reasons = @{
            'Signature.Unsigned'   = 'The file is not signed, so nothing vouches for who made it.'
            'Signature.Invalid'    = 'The file was changed after it was signed.'
            'Signature.NotTrusted' = 'Signed with a certificate Windows does not trust (self-made, revoked or expired without a timestamp).'
        }
        if ($byStatus.ContainsKey($status)) {
            $hit = $byStatus[$status]
            ConvertTo-BkIndicator -Id $hit.Id -Category Malicious -Severity $hit.Severity -Reason $reasons[$hit.Id]
        } else {
            ConvertTo-BkIndicator -Id 'Signature.Unverified' -Category Malicious -Severity Low -Reason 'Windows could not check the signature.' -Detail $status
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($file.OriginalFilename)) {
        $name = $file.FileName
        $original = $file.OriginalFilename -replace '(?i)\.mui$', ''
        if ([IO.Path]::GetExtension($original) -eq '') {
            $name = [IO.Path]::GetFileNameWithoutExtension($name)
        }
        if ($original -ne $name) {
            $severity = if ($status -eq 'Valid') { 'Low' } else { 'Medium' }
            ConvertTo-BkIndicator -Id 'Signature.NameMismatch' -Category Malicious -Severity $severity -Reason 'The file name differs from the name inside the file, so it may have been renamed.' -Detail "File name '$($file.FileName)', original name '$($file.OriginalFilename)'"
        }
    }
}
