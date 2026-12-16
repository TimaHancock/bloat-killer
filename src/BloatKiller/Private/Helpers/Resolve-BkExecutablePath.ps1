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

        '/' is read as '\'. A bare name with characters a file name can't have
        returns $null. A relative PATH entry (., bin) or App Paths value is
        skipped: it would depend on the current folder. A candidate that is
        there but can't be read is taken as the program (with a Write-Verbose
        message), not skipped for a later copy. Files and registry are read
        through Get-BkFileItem and Read-BkRegistryKey; SystemRoot and PATH
        come from this process's environment, as in ConvertTo-BkExpandedPath.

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

    # Cleaned-up text with '/' read as '\' (Windows accepts both), or $null.
    $normalise = {
        param([AllowNull()][string] $Text)
        $clean = ConvertTo-BkExpandedPath -Path $Text
        if ($null -ne $clean) {
            $clean.Replace('/', '\')
        }
    }
    # A full path: C:\... or \\server\...
    $isFull = { param([AllowNull()][string] $Text) $Text -match '^[A-Za-z]:\\' -or "$Text".StartsWith('\\') }

    $text = & $normalise $Path
    if ($null -eq $text) {
        return $null
    }
    if (& $isFull $text) {
        return $text
    }
    # A relative path with a folder can't be placed; a name with characters a
    # file name can't have (a damaged entry, "C:x.exe") is no program.
    if ($text.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0) {
        return $null
    }
    $name = $text
    if ([System.IO.Path]::GetExtension($name) -eq '') {
        $name = "$name.exe"
    }

    $folders = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($folder in @("$env:SystemRoot\System32", "$env:SystemRoot\System", $env:SystemRoot) + @("$env:Path" -split ';')) {
        $clean = & $normalise $folder
        # A relative PATH entry (., bin) depends on the current folder: skipped.
        if (& $isFull $clean) {
            $clean = $clean.TrimEnd('\')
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
            $registered = & $normalise ([string]$key.Values[''])
            if (& $isFull $registered) {
                return $registered
            }
        }
    }
    $null
}
