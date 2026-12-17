function Get-BkOrigin {
    <#
    .SYNOPSIS
        Finds the installed program or Store package a file belongs to.

    .DESCRIPTION
        The Origin section of the context card (PLAN.md section 4.1). It reads
        no files or registry: it matches the path against a list from
        Get-BkInstalledProgram, so the registry is read once even for several
        files. Folder locations (Windows, Program Files, your profile...) come
        from this process's environment. The path is cleaned up first with
        ConvertTo-BkWindowsPath. Hidden system components (IsHidden) can own
        files too: a runtime Settings doesn't list is still the owner.

          1. Store package: a file under \WindowsApps\<Name_Version_Arch_Res_Publisher>\
             (Name and Version from the folder), or under a family-named
             folder <Name_PublisherId> in the Windows SystemApps folder or the
             app-alias folder %LOCALAPPDATA%\Microsoft\WindowsApps
             (PackageFamilyName, no version).
          2. Otherwise, the program whose folder holds the file. A program's
             folder is its InstallLocation; only when that is missing or
             unusable, the folder of its DisplayIcon; then of its uninstaller.
             The deepest folder wins; at the same depth InstallLocation beats
             DisplayIcon beats UninstallString, then the name decides.
          3. Otherwise $null.

        A folder never claims files when it is:
          - not a full path (an uninstaller given as MsiExec.exe has none);
          - too broad to mean anything: a drive root or network share root,
            C:\Users, the Windows folder, System32, SysWOW64, the Installer
            cache, Program Files and Common Files (both), ProgramData, Public,
            the user profile, AppData and its Local, LocalLow, Roaming and
            Local\Programs folders;
          - in a place where unrelated files gather: Temp, Downloads, Desktop
            (their default locations), or any folder inside them.
        So no program can vouch for a file only because its installer was
        once run from Downloads. Comparison ignores case and always ends at a
        '\', so FakeVendor doesn't claim FakeVendor2.

    .PARAMETER Path
        The full path of the file.

    .PARAMETER Program
        Installed programs, as Get-BkInstalledProgram lists them (may be empty).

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
        [AllowNull()]
        [AllowEmptyCollection()]
        [psobject[]] $Program
    )

    $newOrigin = {
        param([hashtable] $Fields)
        [pscustomobject]@{
            PSTypeName        = 'BloatKiller.Origin'
            Kind              = $Fields['Kind']
            Name              = $Fields['Name']
            Publisher         = $Fields['Publisher']
            Version           = $Fields['Version']
            InstallDate       = $Fields['InstallDate']
            InstallLocation   = $Fields['InstallLocation']
            Scope             = $Fields['Scope']
            IsMsi             = $Fields['IsMsi']
            PackageFullName   = $Fields['PackageFullName']
            PackageFamilyName = $Fields['PackageFamilyName']
            MatchedBy         = $Fields['MatchedBy']
            Source            = $Fields['Source']
        }
    }

    # A folder as "C:\X\" (trailing '\'), or $null.
    $asFolder = {
        param([AllowNull()][string] $Folder)
        $clean = ConvertTo-BkWindowsPath -Path $Folder
        if ($null -ne $clean) {
            $clean.TrimEnd('\') + '\'
        }
    }
    # The folder holding a file, as "C:\X\".
    $parentOf = {
        param([string] $File)
        $File = $File.TrimEnd('\')
        $File.Substring(0, $File.LastIndexOf('\') + 1)
    }
    # Starts-with, ignoring case.
    $isUnder = {
        param([string] $Child, [AllowNull()][string] $Parent)
        $null -ne $Parent -and $Child.StartsWith($Parent, [System.StringComparison]::OrdinalIgnoreCase)
    }

    $file = ConvertTo-BkWindowsPath -Path $Path
    if ($null -eq $file) {
        return $null
    }
    $fileFolder = & $parentOf $file

    # 1. Store packages.
    if ($file -match '^(?<root>.*\\WindowsApps\\)(?<folder>[^\\_]+_[^\\_]+_[^\\_]+_[^\\_]*_[^\\_]+)\\') {
        $parts = $Matches['folder'] -split '_'
        return & $newOrigin @{
            Kind            = 'StorePackage'
            Name            = $parts[0]
            Version         = $parts[1]
            InstallLocation = $Matches['root'] + $Matches['folder']
            PackageFullName = $Matches['folder']
            MatchedBy       = 'PackageFolder'
        }
    }
    foreach ($root in @((& $asFolder "$env:SystemRoot\SystemApps"), (& $asFolder "$env:LOCALAPPDATA\Microsoft\WindowsApps"))) {
        if ((& $isUnder $fileFolder $root) -and $fileFolder.Substring($root.Length) -match '^(?<folder>[^\\_]+_[^\\_]+)\\') {
            return & $newOrigin @{
                Kind              = 'StorePackage'
                Name              = ($Matches['folder'] -split '_')[0]
                InstallLocation   = $root + $Matches['folder']
                PackageFamilyName = $Matches['folder']
                MatchedBy         = 'PackageFolder'
            }
        }
    }

    # 2. Installed programs.
    $tooBroad = @{}
    foreach ($folder in @(
            "$env:SystemDrive\Users", $env:SystemRoot, "$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64", "$env:SystemRoot\Installer",
            $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:CommonProgramFiles, ${env:CommonProgramFiles(x86)},
            $env:ProgramData, $env:PUBLIC, $env:USERPROFILE, "$env:USERPROFILE\AppData", "$env:USERPROFILE\AppData\LocalLow",
            $env:LOCALAPPDATA, $env:APPDATA, "$env:LOCALAPPDATA\Programs")) {
        $broadFolder = & $asFolder $folder
        if ($null -ne $broadFolder) {
            $tooBroad[$broadFolder.ToUpperInvariant()] = $true
        }
    }
    $clutterFolders = @(foreach ($folder in @($env:TEMP, $env:TMP, "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Desktop")) { & $asFolder $folder })
    $isUsable = {
        param([AllowNull()][string] $Folder)
        # Not full, a drive root (C:\) or a share root (\\server\share\).
        if (-not (Test-BkFullPath $Folder) -or $Folder -match '^[A-Za-z]:\\$' -or $Folder -match '^\\\\[^\\]+\\[^\\]+\\$') {
            return $false
        }
        if ($tooBroad.ContainsKey($Folder.ToUpperInvariant())) {
            return $false
        }
        foreach ($place in $clutterFolders) {
            if (& $isUnder $Folder $place) {
                return $false
            }
        }
        $true
    }

    $best = $null
    $rank = @{ InstallLocation = 0; DisplayIcon = 1; UninstallString = 2 }
    foreach ($candidate in @($Program | Where-Object { $null -ne $_ })) {
        # DisplayIcon and the uninstaller are file paths: their folder is
        # everything up to the last '\', so an icon index ("app.exe",0) after
        # the name doesn't matter.
        $sources = [ordered]@{
            InstallLocation = $candidate.InstallLocation
            DisplayIcon     = $candidate.DisplayIcon
            UninstallString = (Split-BkCommandLine -CommandLine ([string]$candidate.UninstallString)).ExecutablePath
        }
        foreach ($kind in @($sources.Keys)) {
            $folder = & $asFolder $sources[$kind]
            if ($null -ne $folder -and $kind -ne 'InstallLocation') {
                $folder = & $parentOf $folder
            }
            if (-not (& $isUsable $folder)) {
                continue    # unusable: fall back to the next source
            }
            if (& $isUnder $fileFolder $folder) {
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
            }
            break    # the first usable source is this program's folder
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
