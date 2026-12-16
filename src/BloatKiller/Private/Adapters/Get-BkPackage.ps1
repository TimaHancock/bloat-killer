function Get-BkPackage {
    <#
    .SYNOPSIS
        Finds the installed package of a package family for the current user (read-only).

    .DESCRIPTION
        Adapter around two documented Windows APIs: GetPackagesByPackageFamily
        and GetPackagePathByFullName. Returns plain data so tests can fake it.

        Contract:
          - Family installed for this user -> { FullName; InstallPath } of its
            main package (the newest, if two versions are registered). Resource
            packages in the same family (a non-empty resource ID in the full
            name) are never chosen; a family with only those throws.
          - Family not installed           -> $null.
          - Any other failure (a Windows error code, or Add-Type blocked) -> thrown.

    .PARAMETER FamilyName
        The package family name, Name_PublisherId.

    .OUTPUTS
        BloatKiller.Package, or $null.

    .EXAMPLE
        Get-BkPackage -FamilyName 'Contoso.FakeChat_8fakepub01'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Package')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $FamilyName
    )

    Initialize-BkNativeMethod
    $success = 0
    $insufficientBuffer = 122
    $noPackage = 15700    # APPMODEL_ERROR_NO_PACKAGE

    # Two calls: the first asks how much room the names need.
    [uint32] $count = 0
    [uint32] $bufferLength = 0
    $result = [BloatKiller.NativeMethods]::GetPackagesByPackageFamily($FamilyName, [ref] $count, $null, [ref] $bufferLength, $null)
    if ($result -eq $noPackage -or ($result -eq $success -and $count -eq 0)) {
        return $null
    }
    if ($result -ne $insufficientBuffer) {
        throw "GetPackagesByPackageFamily failed for '$FamilyName' (error $result)."
    }
    $pointers = New-Object -TypeName 'IntPtr[]' -ArgumentList $count
    $buffer = New-Object -TypeName 'char[]' -ArgumentList $bufferLength
    $result = [BloatKiller.NativeMethods]::GetPackagesByPackageFamily($FamilyName, [ref] $count, $pointers, [ref] $bufferLength, $buffer)
    if ($result -ne $success) {
        throw "GetPackagesByPackageFamily failed for '$FamilyName' (error $result)."
    }

    # The buffer holds the full names one after another, each ending in a null.
    # Full name: Name_Version_Architecture_ResourceId_PublisherId.
    $fullNames = @((New-Object -TypeName string -ArgumentList (, $buffer)).Split([char]0) | Where-Object { $_ })
    $main = @($fullNames | Where-Object { ($_ -split '_')[3] -eq '' })
    if ($main.Count -eq 0) {
        throw "Package family '$FamilyName' has no main package installed, only: $($fullNames -join ', ')."
    }
    # During an update two versions can be registered: take the newest.
    $fullName = @($main | Sort-Object -Property { ($_ -split '_')[1] -as [version] } -Descending)[0]

    [uint32] $pathLength = 0
    $result = [BloatKiller.NativeMethods]::GetPackagePathByFullName($fullName, [ref] $pathLength, $null)
    if ($result -ne $insufficientBuffer) {
        throw "GetPackagePathByFullName failed for '$fullName' (error $result)."
    }
    $path = New-Object -TypeName System.Text.StringBuilder -ArgumentList ([int] $pathLength)
    $result = [BloatKiller.NativeMethods]::GetPackagePathByFullName($fullName, [ref] $pathLength, $path)
    if ($result -ne $success) {
        throw "GetPackagePathByFullName failed for '$fullName' (error $result)."
    }

    [pscustomobject]@{
        PSTypeName  = 'BloatKiller.Package'
        FullName    = $fullName
        InstallPath = $path.ToString()
    }
}
