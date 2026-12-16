function Select-BkMainPackage {
    <#
    .SYNOPSIS
        Picks the package to read from the full names registered for one package family.

    .DESCRIPTION
        A full name is Name_Version_Architecture_ResourceId_PublisherId. A main
        package has an empty ResourceId; resource packages (language or scale
        packs) have one and hold no manifest worth reading, so they are never
        picked. During an update two versions of the main package can be
        registered: the newest is picked.

        Throws if no main package is listed (only resource packages).

    .PARAMETER FullName
        The package full names, as GetPackagesByPackageFamily lists them.

    .PARAMETER FamilyName
        The family they belong to; used only in the error message.

    .OUTPUTS
        System.String

    .EXAMPLE
        Select-BkMainPackage -FamilyName 'Contoso.FakeChat_8fakepub01' -FullName 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01', 'Contoso.FakeChat_1.2.3.0_neutral_split.scale-200_8fakepub01'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $FullName,

        [Parameter(Mandatory = $true)]
        [string] $FamilyName
    )

    $main = foreach ($name in $FullName) {
        $parts = $name -split '_'
        if ($parts.Count -eq 5 -and $parts[3] -eq '') {
            [pscustomobject]@{ FullName = $name; Version = $parts[1] -as [version] }
        }
    }
    if ($null -eq $main) {
        throw "Package family '$FamilyName' has no main package installed, only: $($FullName -join ', ')."
    }
    @($main | Sort-Object -Property Version -Descending)[0].FullName
}
