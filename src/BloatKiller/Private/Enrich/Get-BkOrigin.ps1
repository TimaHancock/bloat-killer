function Get-BkOrigin {
    <#
    .SYNOPSIS
        Finds the installed program or Store package a file belongs to.

    .DESCRIPTION
        The Origin section of the context card (PLAN.md section 4.1). No system
        access: it matches the path against a list from Get-BkInstalledProgram,
        so the registry is read once even for several files.

          1. A file under \WindowsApps\<package>\ or \SystemApps\<package>\
             belongs to that Store package (Name and Version from the folder
             name; a 2-part Name_PublisherId folder has no version).
          2. Otherwise, the program whose folder holds the file. A program's
             folder is its InstallLocation, else the folder of its DisplayIcon,
             else the folder of its uninstaller. The deepest folder wins; at the
             same depth InstallLocation beats DisplayIcon beats UninstallString,
             then the name decides.
          3. Otherwise $null.

        A folder too broad to mean anything never matches: a drive root, the
        Windows folder, System32, SysWOW64, Program Files (both), ProgramData,
        the user profile, AppData (Local, Roaming, Local\Programs). So
        MsiExec.exe as an uninstaller, or a vendor that wrote
        "C:\Program Files" as its location, claims nothing; nor does a bare
        name (an uninstaller given as MsiExec.exe has no folder). Comparison ignores
        case and always ends at a '\', so FakeVendor doesn't claim FakeVendor2.

    .PARAMETER Path
        The full path of the file.

    .PARAMETER Program
        Installed programs, as Get-BkInstalledProgram lists them.

    .OUTPUTS
        BloatKiller.Origin, or $null.

    .EXAMPLE
        $programs = @(Get-BkInstalledProgram)
        Get-BkOrigin -Path 'C:\Program Files\FakeVendor\updater.exe' -Program $programs
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Origin')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [psobject[]] $Program
    )

    $newOrigin = {
        param([hashtable] $Fields)
        [pscustomobject]@{
            PSTypeName      = 'BloatKiller.Origin'
            Kind            = $Fields['Kind']
            Name            = $Fields['Name']
            Publisher       = $Fields['Publisher']
            Version         = $Fields['Version']
            InstallDate     = $Fields['InstallDate']
            InstallLocation = $Fields['InstallLocation']
            Scope           = $Fields['Scope']
            IsMsi           = $Fields['IsMsi']
            PackageFullName = $Fields['PackageFullName']
            MatchedBy       = $Fields['MatchedBy']
            Source          = $Fields['Source']
        }
    }

    # A folder as "C:\x\" (trailing '\'), or $null.
    $asFolder = {
        param([AllowNull()][string] $Folder)
        $clean = ConvertTo-BkExpandedPath -Path $Folder
        if ($null -eq $clean) {
            return $null
        }
        $clean.Replace('/', '\').TrimEnd('\') + '\'
    }

    # 1. Store packages.
    if ($Path -match '\\(?:WindowsApps|SystemApps)\\(?<folder>[^\\]+)\\') {
        $folder = $Matches['folder']
        $parts = $folder -split '_'
        if ($parts.Count -eq 5 -or $parts.Count -eq 2) {
            $packageRoot = $Path.Substring(0, $Path.IndexOf("\$folder\", [System.StringComparison]::OrdinalIgnoreCase) + $folder.Length + 1)
            return & $newOrigin @{
                Kind            = 'StorePackage'
                Name            = $parts[0]
                Version         = if ($parts.Count -eq 5) { $parts[1] } else { $null }
                InstallLocation = $packageRoot
                PackageFullName = $folder
                MatchedBy       = 'PackageFolder'
            }
        }
    }

    # 2. Installed programs.
    $tooBroad = @{}
    foreach ($folder in @(
            $env:SystemRoot, "$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64",
            $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:ProgramData,
            $env:USERPROFILE, $env:LOCALAPPDATA, $env:APPDATA, "$env:LOCALAPPDATA\Programs")) {
        $normal = & $asFolder $folder
        if ($null -ne $normal) {
            $tooBroad[$normal.ToUpperInvariant()] = $true
        }
    }
    $fileFolder = $Path.Substring(0, $Path.LastIndexOf('\') + 1)
    $best = $null
    $rank = @{ InstallLocation = 0; DisplayIcon = 1; UninstallString = 2 }
    foreach ($candidate in $Program) {
        # DisplayIcon and the uninstaller are file paths: their folder is
        # everything up to the last '\', so an icon index ("app.exe",0) after
        # the name doesn't matter.
        $folders = [ordered]@{
            InstallLocation = $candidate.InstallLocation
            DisplayIcon     = $candidate.DisplayIcon
            UninstallString = (Split-BkCommandLine -CommandLine ([string]$candidate.UninstallString)).ExecutablePath
        }
        foreach ($kind in @($folders.Keys)) {
            $folder = & $asFolder $folders[$kind]
            if ($null -ne $folder -and $kind -ne 'InstallLocation') {
                $folder = $folder.TrimEnd('\')
                $folder = $folder.Substring(0, $folder.LastIndexOf('\') + 1)
            }
            # Only full paths count: a bare name (MsiExec.exe) has no folder.
            $isFull = $folder -match '^[A-Za-z]:\\.' -or $folder -match '^\\\\[^\\]'
            if (-not $isFull -or $tooBroad.ContainsKey($folder.ToUpperInvariant())) {
                continue
            }
            if ($fileFolder.StartsWith($folder, [System.StringComparison]::OrdinalIgnoreCase)) {
                # Deeper folder, then stronger evidence, then name.
                $better = $null -eq $best
                if (-not $better -and $folder.Length -ne $best.Folder.Length) {
                    $better = $folder.Length -gt $best.Folder.Length
                } elseif (-not $better -and $rank[$kind] -ne $rank[$best.Kind]) {
                    $better = $rank[$kind] -lt $rank[$best.Kind]
                } elseif (-not $better) {
                    $better = [string]::Compare($candidate.Name, $best.Program.Name, [System.StringComparison]::OrdinalIgnoreCase) -lt 0
                }
                if ($better) {
                    $best = @{ Program = $candidate; Folder = $folder; Kind = $kind }
                }
                break    # this program's strongest matching folder
            }
        }
    }
    if ($null -eq $best) {
        return $null
    }
    & $newOrigin @{
        Kind            = 'Program'
        Name            = $best.Program.Name
        Publisher       = $best.Program.Publisher
        Version         = $best.Program.Version
        InstallDate     = $best.Program.InstallDate
        InstallLocation = $best.Folder.TrimEnd('\')
        Scope           = $best.Program.Scope
        IsMsi           = $best.Program.IsMsi
        MatchedBy       = $best.Kind
        Source          = $best.Program.Source
    }
}
