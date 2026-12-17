function Test-BkHostProgram {
    <#
    .SYNOPSIS
        Tells whether a program file is a host that runs other code (svchost, rundll32, cmd, a script host, a runtime).

    .DESCRIPTION
        Such a file says nothing about what runs: every task that starts
        rundll32 is not the same program, and every svchost is a different
        group of services. Matching by file (Get-BkStartMethod) and grouping
        processes by file (Get-BloatInfo) skip these. Decided by file name.

    .PARAMETER Path
        A program file path (or a bare file name).

    .OUTPUTS
        System.Boolean

    .EXAMPLE
        Test-BkHostProgram -Path 'C:\Windows\System32\rundll32.exe'

        True
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Path
    )

    $hostPrograms = @(
        # Windows hosts and launchers
        'svchost.exe', 'rundll32.exe', 'dllhost.exe', 'regsvr32.exe', 'msiexec.exe', 'conhost.exe', 'taskhostw.exe',
        'explorer.exe', 'cmd.exe', 'wmic.exe', 'schtasks.exe', 'forfiles.exe',
        # Script hosts and runtimes
        'wscript.exe', 'cscript.exe', 'mshta.exe', 'powershell.exe', 'pwsh.exe', 'java.exe', 'javaw.exe',
        'python.exe', 'pythonw.exe', 'py.exe', 'pyw.exe', 'node.exe'
    )
    $hostPrograms -contains ($Path -split '\\')[-1]
}
