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

        Reads the system only through Get-BkFileItem and Read-BkRegistryKey.
        A folder that can't be read is skipped with a Write-Verbose message.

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

    $text = ConvertTo-BkExpandedPath -Path $Path
    if ($null -eq $text) {
        return $null
    }
    if ($text -match '^[A-Za-z]:\\' -or $text.StartsWith('\\')) {
        return $text
    }
    if ($text.Contains('\') -or $text.Contains('/')) {
        return $null
    }
    $name = $text
    if ([System.IO.Path]::GetExtension($name) -eq '') {
        $name = "$name.exe"
    }

    $folders = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($folder in @("$env:SystemRoot\System32", "$env:SystemRoot\System", $env:SystemRoot) + @("$env:Path" -split ';')) {
        $clean = ConvertTo-BkExpandedPath -Path $folder
        if ($null -ne $clean) {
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
            Write-Verbose "Could not check '$candidate': $($_.Exception.Message)"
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
