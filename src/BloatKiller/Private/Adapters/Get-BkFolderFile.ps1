function Get-BkFolderFile {
    <#
    .SYNOPSIS
        Lists the files in one folder (hidden ones included) without changing anything.

    .DESCRIPTION
        Adapter around Get-ChildItem. Returns plain data so tests can fake it.

        Contract:
          - Folder exists         -> one object per file (Name, FullName); no subfolders.
          - Folder does not exist -> nothing.
          - Any other failure (for example access denied) -> the error is thrown.

    .PARAMETER Path
        The folder to list.

    .OUTPUTS
        BloatKiller.FolderFile

    .EXAMPLE
        Get-BkFolderFile -Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.FolderFile')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    try {
        $files = Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction Stop
    } catch [System.Management.Automation.ItemNotFoundException] {
        return
    }

    foreach ($file in $files) {
        [pscustomobject]@{
            PSTypeName = 'BloatKiller.FolderFile'
            Name       = $file.Name
            FullName   = $file.FullName
        }
    }
}
