function Get-BkProgramFile {
    <#
    .SYNOPSIS
        Gives the full path of the file(s) a scan item runs.

    .DESCRIPTION
        The one place that answers "which file is this item?", so items of
        different kinds can be matched by file (Get-BkStartMethod):
          - process        -> Path
          - service        -> ServiceDll when it has one (a service inside a
                              shared svchost.exe), else ExecutablePath
          - startup entry  -> ExecutablePath
          - scheduled task -> every action's ExecutablePath: programs, and the
                              DLL behind a COM-handler action

        Each path is cleaned up and, for a bare name, searched for with
        Resolve-BkExecutablePath (not with -NoSearch). Paths that can't be placed are left out; a
        path given twice (in any case) is returned once. A path that still
        holds a %VARIABLE% is left out too: collectors expand variables, except
        that the task collector keeps per-user ones (%LOCALAPPDATA%...) as
        written for a task that runs as someone else; expanding them here
        would point into your profile.

    .PARAMETER Item
        A BloatKiller.Process, BloatKiller.Service, BloatKiller.StartupItem or
        BloatKiller.ScheduledTask from a scan. Anything else is an error
        (Get-BkItemKind).

    .PARAMETER NoSearch
        Only full paths: a bare name is left out instead of searched for, so
        nothing on disk or in the registry is read. For callers that must not
        read the system (indicators). Without it, nothing changes.

    .OUTPUTS
        System.String (none, one or several).

    .EXAMPLE
        $scan = Invoke-BloatScan -Category Service
        Get-BkProgramFile -Item ($scan.Services | Where-Object Name -EQ 'FakeService')
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Item,

        [switch] $NoSearch
    )

    $paths = switch (Get-BkItemKind -Item $Item) {
        'Process' { $Item.Path }
        'Service' { if ($Item.ServiceDll) { $Item.ServiceDll } else { $Item.ExecutablePath } }
        'StartupItem' { $Item.ExecutablePath }
        'ScheduledTask' { @($Item.Actions) | Where-Object { $null -ne $_ } | ForEach-Object { $_.ExecutablePath } }
    }

    $seen = @{}    # PowerShell hashtables ignore case, as Windows paths do
    foreach ($path in @($paths)) {
        if ([string]$path -match '%[^%\\]+%') {
            continue
        }
        if ($NoSearch) {
            $clean = ConvertTo-BkWindowsPath -Path $path
            $full = if (Test-BkFullPath $clean) { $clean }                      # (anchor H1)
        } else {
            $full = Resolve-BkExecutablePath -Path $path
        }
        if ($null -ne $full -and -not $seen.ContainsKey($full)) {
            $seen[$full] = $true
            $full
        }
    }
}
