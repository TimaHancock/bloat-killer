function Test-BkRunsAnyFile {
    <#
    .SYNOPSIS
        Tells whether a scan item runs any of the given program files.

    .DESCRIPTION
        Compares the item's program files (Get-BkProgramFile) with the given
        paths, ignoring case. The one matching rule for "the same program":
        Get-BkStartMethod uses it for start entries and Get-BkInfoCard for
        running copies.

    .PARAMETER Item
        A process, service, startup entry or scheduled task from a scan.

    .PARAMETER Path
        Full program file paths.

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkRunsAnyFile -Item $scan.Processes[0] -Path 'C:\Program Files\FakeVendor\fakeapp.exe'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Item,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]] $Path
    )

    $wanted = @{}    # PowerShell hashtables ignore case, as Windows paths do
    foreach ($file in $Path) {
        $wanted[$file] = $true
    }
    @(Get-BkProgramFile -Item $Item | Where-Object { $wanted.ContainsKey($_) }).Count -gt 0
}
