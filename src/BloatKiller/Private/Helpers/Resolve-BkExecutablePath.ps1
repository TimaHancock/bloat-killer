function Resolve-BkExecutablePath {
    <#
    .SYNOPSIS
        Finds the file a stored program path points to, searching folders for a bare name such as powershell.exe.

    .DESCRIPTION
        Collectors report a program as stored (ConvertTo-BkExpandedPath only
        cleans up the text). This is the one place that searches folders.

          - A full path (C:\..., \\server\...) is returned as it is, found or not.
          - A bare name is searched the way Windows starts one: System32,
            System, the Windows folder, then each folder on PATH, then App Paths
            (HKCU, then HKLM), which the shell also uses for Run keys and
            shortcuts. The program's own folder and the current folder come
            first for Windows, but aren't known for a stored entry, so the
            result is a best guess. A name without an extension gets .exe.
          - A relative path with a folder (bin\x.exe) can't be placed: $null.
          - A bare name found nowhere: $null.

        '/' is read as '\'. A relative PATH entry (., bin) is skipped: it would
        depend on the current folder. A candidate that is there but can't be
        read is taken as the program (with a Write-Verbose message), not
        skipped for a later copy. Reads the system only through
        Get-BkFileItem and Read-BkRegistryKey.

    .PARAMETER Path
        The program as a collector reports it.

    .OUTPUTS
        System.String, or $null.

    .EXAMPLE
        Resolve-BkExecutablePath -Path 'powershell.exe'

        C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe (found through PATH)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Path
    )

    # A full path: C:\... or \\server\... ('/' works as '\' for Windows).
    $isFull = { param([string] $Text) $Text -match '^[A-Za-z]:\\' -or $Text.StartsWith('\\') }

    $text = ConvertTo-BkExpandedPath -Path $Path
    if ($null -eq $text) {
        return $null
    }
    $text = $text.Replace('/', '\')
    if (& $isFull $text) {
        return $text
    }
    if ($text.Contains('\')) {
        return $null
    }
    $name = $text
    if ([System.IO.Path]::GetExtension($name) -eq '') {
        $name = "$name.exe"
    }

    $folders = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($folder in @("$env:SystemRoot\System32", "$env:SystemRoot\System", $env:SystemRoot) + @("$env:Path" -split ';')) {
        $clean = ConvertTo-BkExpandedPath -Path $folder
        # A relative PATH entry (., bin) depends on the current folder: skipped.
        if ($null -ne $clean -and (& $isFull $clean.Replace('/', '\'))) {
            $clean = $clean.Replace('/', '\').TrimEnd('\')
            if (-not ($folders -contains $clean)) {
                $folders.Add($clean)
            }
        }
    }
    foreach ($folder in $folders) {
        $candidate = "$folder\$name"
        try {
            if ($null -ne (Get-BkFileItem -Path $candidate)) {
                return $candidate
            }
        } catch {
            # Something is there but can't be read: stop here rather than
            # report a later copy, which may not be the one Windows runs.
            Write-Verbose "Could not check '$candidate' (taken as the program): $($_.Exception.Message)"
            return $candidate
        }
    }

    foreach ($hive in 'HKCU', 'HKLM') {
        $key = Read-BkRegistryKey -Path "${hive}:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$name"
        if ($null -ne $key) {
            $registered = ConvertTo-BkExpandedPath -Path ([string]$key.Values[''])
            if ($null -ne $registered) {
                return $registered
            }
        }
    }
    $null
}
