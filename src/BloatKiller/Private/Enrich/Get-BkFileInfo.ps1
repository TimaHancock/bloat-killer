function Get-BkFileInfo {
    <#
    .SYNOPSIS
        Describes a program file: what it is (version resource) and whether its signature can be trusted (read-only).

    .DESCRIPTION
        The Identity and Trust sections of the context card (PLAN.md section 4.1).
        Finds the file with Resolve-BkExecutablePath (a bare name such as
        powershell.exe is searched for), then reads it through three adapters:
        Get-BkFileItem (size, dates, version resource), Get-BkFileSignature and
        Get-BkFileHash (SHA-256, kept on this computer).

        Never throws for a file problem. Each part that fails is left $null
        with a Write-Verbose message naming the part and the reason; the other
        parts are still filled:
          - not found: Path $null (bare name) or Exists $false; nothing read
          - size and version unreadable: Exists $null (unknown)
          - signature or hash unreadable (for example a locked file): those
            fields $null
        Empty version text becomes $null. Signer, Issuer and TimeStamper are
        the certificates' common names (CN); SignerSubject is the full subject.

    .PARAMETER Path
        A program path as a collector reports it (full, or a bare name).

    .OUTPUTS
        BloatKiller.FileInfo

    .EXAMPLE
        Get-BkFileInfo -Path 'powershell.exe' | Format-List Path, Company, SignatureStatus, Signer
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.FileInfo')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [AllowEmptyString()]
        [string] $Path
    )

    # Empty or whitespace text becomes $null.
    $textOrNull = {
        param([AllowNull()][string] $Text)
        if ([string]::IsNullOrWhiteSpace($Text)) {
            return $null
        }
        $Text.Trim()
    }

    # The CN of a certificate subject; quoted when the name has a comma.
    $commonNameOf = {
        param([AllowNull()][string] $Subject)
        if ($Subject -match '(?:^|,)\s*CN=(?:"(?<name>[^"]*)"|(?<name>[^,]*))') {
            return & $textOrNull $Matches['name']
        }
        $null
    }

    $info = [ordered]@{
        PSTypeName       = 'BloatKiller.FileInfo'
        RequestedPath    = $Path
        Path             = Resolve-BkExecutablePath -Path $Path
        Exists           = $false
        FileName         = $null
        Description      = $null
        Product          = $null
        Company          = $null
        Version          = $null
        ProductVersion   = $null
        OriginalFilename = $null
        SizeKB           = $null
        CreatedAt        = $null
        ModifiedAt       = $null
        SignatureStatus  = $null
        SignatureType    = $null
        IsOSBinary       = $null
        Signer           = $null
        SignerSubject    = $null
        Issuer           = $null
        TimeStamper      = $null
        Sha256           = $null
    }
    if ($null -eq $info.Path) {
        Write-Verbose "Could not find program '$Path'."
        return [pscustomobject]$info
    }
    $info.FileName = [System.IO.Path]::GetFileName($info.Path)

    try {
        $item = Get-BkFileItem -Path $info.Path
    } catch {
        $item = $null
        $info.Exists = $null
        Write-Verbose "Could not read the details of '$($info.Path)': $($_.Exception.Message)"
    }
    if ($null -ne $item) {
        $info.Exists = $true
        $info.Description = & $textOrNull $item.FileDescription
        $info.Product = & $textOrNull $item.ProductName
        $info.Company = & $textOrNull $item.CompanyName
        $info.Version = & $textOrNull $item.FileVersion
        $info.ProductVersion = & $textOrNull $item.ProductVersion
        $info.OriginalFilename = & $textOrNull $item.OriginalFilename
        $info.SizeKB = [math]::Round([double]$item.Length / 1KB, 1)
        $info.CreatedAt = $item.CreationTime
        $info.ModifiedAt = $item.LastWriteTime
    } elseif ($info.Exists -eq $false) {
        Write-Verbose "No file at '$($info.Path)'."
        return [pscustomobject]$info
    }

    try {
        $signature = Get-BkFileSignature -Path $info.Path
        $info.SignatureStatus = $signature.Status
        $info.SignatureType = $signature.SignatureType
        $info.IsOSBinary = $signature.IsOSBinary
        $info.Signer = & $commonNameOf $signature.SignerSubject
        $info.SignerSubject = & $textOrNull $signature.SignerSubject
        $info.Issuer = & $commonNameOf $signature.IssuerSubject
        $info.TimeStamper = & $commonNameOf $signature.TimeStamperSubject
    } catch {
        Write-Verbose "Could not check the signature of '$($info.Path)': $($_.Exception.Message)"
    }

    try {
        $info.Sha256 = Get-BkFileHash -Path $info.Path
    } catch {
        Write-Verbose "Could not hash '$($info.Path)': $($_.Exception.Message)"
    }

    [pscustomobject]$info
}
