function Get-BkLocationIndicator {
    <#
    .SYNOPSIS
        Finds a program that runs from an unusual place: the Recycle Bin, Temp, Public, the ProgramData root or an unowned AppData folder.

    .DESCRIPTION
        An indicator family (PLAN.md section 4.3). It checks every program
        file of the item (Card.StartMethods.ProgramFiles, host programs
        included), matching the path text by pattern so other users' folders
        and 8.3 names match too. Each path takes its first matching place
        (Temp before AppData). One indicator per place, with the paths in
        Detail. AppData gives nothing when the file is the card's file and an
        installed program owns it, or when the installed-program list is empty
        (owner unknown). A random-looking file or folder name in one of the
        user-writable places adds Location.RandomName (Low).

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context; InstalledPrograms is read.

    .OUTPUTS
        BloatKiller.Indicator, zero or more, at most one per Id.

    .EXAMPLE
        Get-BkLocationIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $places = @(
        @{ Id = 'Location.RecycleBin'; Severity = 'High'; Pattern = '^[A-Za-z]:\\\$Recycle\.Bin\\'; Reason = 'Runs from the Recycle Bin.' }
        @{ Id = 'Location.Temp'; Severity = 'Medium'; Pattern = '\\Temp\\'; Reason = 'Runs from a Temp folder.' }
        @{ Id = 'Location.Public'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\Users\\Public\\'; Reason = 'Runs from the Public folder, which every user can write to.' }
        @{ Id = 'Location.ProgramDataRoot'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\ProgramData\\[^\\]+$'; Reason = 'Runs straight from the ProgramData folder, not from a program''s own subfolder.' }
        @{ Id = 'Location.AppData'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\Users\\[^\\]+\\AppData\\'; Reason = 'Runs from a user''s AppData folder and no installed program owns it.' }
    )
    $isRandom = {
        param([string] $Name)
        $Name -match '^[A-Za-z0-9]{8,}$' -and (
            ($Name -match '^[0-9A-Fa-f]+$' -and $Name -match '[0-9]' -and $Name -match '[A-Fa-f]') -or
            ($Name.Length -ge 10 -and $Name -match '[bcdfghjklmnpqrstvwxzBCDFGHJKLMNPQRSTVWXZ]{6,}'))
    }

    $filePath = if ($null -ne $Card.File) { ConvertTo-BkWindowsPath $Card.File.Path }
    $found = [ordered]@{}
    $randomNames = [Collections.Generic.List[string]]::new()
    foreach ($raw in @($Card.StartMethods.ProgramFiles)) {
        $path = ConvertTo-BkWindowsPath $raw
        if ($null -eq $path) { continue }
        $place = $places | Where-Object { $path -match $_.Pattern } | Select-Object -First 1
        if ($null -eq $place) { continue }
        if ($place.Id -eq 'Location.AppData') {
            $owned = $null -ne $Card.Origin -and $path -eq $filePath
            if ($owned -or @($Context.InstalledPrograms).Count -eq 0) { continue }
        }
        if (-not $found.Contains($place.Id)) { $found[$place.Id] = [Collections.Generic.List[string]]::new() }
        $found[$place.Id].Add($path)

        if ($place.Id -in 'Location.Temp', 'Location.Public', 'Location.ProgramDataRoot', 'Location.AppData') {
            $names = @([IO.Path]::GetFileNameWithoutExtension($path), (Split-Path -Path (Split-Path -Path $path -Parent) -Leaf))
            foreach ($name in $names) {
                if ((& $isRandom $name) -and -not $randomNames.Contains($name)) { $randomNames.Add($name) }
            }
        }
    }

    foreach ($place in $places) {
        if ($found.Contains($place.Id)) {
            ConvertTo-BkIndicator -Id $place.Id -Category Malicious -Severity $place.Severity -Reason $place.Reason -Detail ($found[$place.Id] -join '; ')
        }
    }
    if ($randomNames.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Location.RandomName' -Category Malicious -Severity Low -Reason 'A file or folder name looks randomly generated.' -Detail ($randomNames -join '; ')
    }
}
