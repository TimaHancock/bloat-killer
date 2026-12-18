function Get-BkRuleSet {
    <#
    .SYNOPSIS
        Loads the three rule files that ship with the module, checks them, and returns one rule set.

    .DESCRIPTION
        Reads Data\known-bloat.json, Data\protected.json and Data\lolbins.json
        from the module's own folder (never the current folder), once each per
        call, through Get-BkFileText. Every entry is checked: required fields,
        categories, match keys (an unknown key is refused, because a typo would
        otherwise match nothing), wildcard patterns, regular expressions,
        proof for protected entries, and Ids that are unique across all three
        files. The first problem throws one message naming the file and the
        entry, and nothing is returned.

        The result is a BloatKiller.RuleSet: KnownBloat, HelperNamePatterns,
        Protected, CoreProcesses and Lolbins. Every Match has all six keys
        (ServiceName, TaskPath, FileName, Signer, Company, Product), each a
        string[] that is empty when the file did not list it. Folders have
        their %VARIABLES% expanded. Nothing is cached.

        This reads files that ship with the module; it does not read the system.

    .OUTPUTS
        BloatKiller.RuleSet

    .EXAMPLE
        $rules = Get-BkRuleSet
        $rules.Protected.Count
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.RuleSet')]
    param()

    $matchKeys = @('ServiceName', 'TaskPath', 'FileName', 'Signer', 'Company', 'Product')
    $protectedMatchKeys = @('ServiceName', 'TaskPath', 'FileName', 'Product')
    $module = $MyInvocation.MyCommand.Module
    if (-not $module) {
        throw 'Rule files cannot be found: Get-BkRuleSet must run from inside the BloatKiller module.'
    }
    $dataFolder = Join-Path -Path $module.ModuleBase -ChildPath 'Data'

    # --- small checks, each throwing "Rule file '<file>', entry '<Id or #n>': <problem>" ---------------------------

    function Invoke-RuleFailure([string] $File, [string] $Entry, [string] $Problem) {
        if ($Entry) {
            throw "Rule file '$File', entry '$Entry': $Problem"
        }
        throw "Rule file '$File': $Problem"
    }

    function Get-Field($Object, [string] $Name) {
        $property = $Object.PSObject.Properties[$Name]
        if ($property) { $property.Value }
    }

    # A required text field: present and not blank.
    function Get-RequiredText($Object, [string] $Name, [string] $File, [string] $Entry) {
        $value = Get-Field $Object $Name
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            Invoke-RuleFailure $File $Entry "missing or blank required field '$Name'"
        }
        $value
    }

    # A list of patterns; a single string counts as a one-item list.
    function Get-TextList($Value, [string] $Field, [string] $File, [string] $Entry) {
        $items = @($Value | Where-Object { $null -ne $_ })
        foreach ($item in $items) {
            if ($item -isnot [string]) {
                Invoke-RuleFailure $File $Entry "'$Field' must hold only text patterns, not '$item'"
            }
            if ([string]::IsNullOrWhiteSpace($item)) {
                Invoke-RuleFailure $File $Entry "'$Field' holds a blank pattern"
            }
        }
        , [string[]]$items
    }

    function Assert-Wildcard([string] $Pattern, [string] $File, [string] $Entry) {
        try {
            $null = '' -like $Pattern
        } catch {
            Invoke-RuleFailure $File $Entry "bad wildcard pattern '$Pattern': $($_.Exception.Message)"
        }
    }

    # Match: an object of lists. Returns all six keys, empty when not listed.
    function Get-MatchObject($Raw, [string[]] $Allowed, [string] $File, [string] $Entry) {
        if ($null -eq $Raw -or $Raw -isnot [System.Management.Automation.PSCustomObject]) {
            Invoke-RuleFailure $File $Entry "missing 'Match' (an object of match keys)"
        }
        foreach ($name in $Raw.PSObject.Properties.Name) {
            if ($Allowed -cnotcontains $name) {
                Invoke-RuleFailure $File $Entry "unknown match key '$name' (allowed: $($Allowed -join ', '))"
            }
        }
        $result = [ordered]@{}
        $any = $false
        foreach ($key in $matchKeys) {
            $patterns = Get-TextList (Get-Field $Raw $key) $key $File $Entry
            foreach ($pattern in $patterns) { Assert-Wildcard $pattern $File $Entry }
            if ($patterns.Count -gt 0) { $any = $true }
            $result[$key] = $patterns
        }
        if (-not $any) {
            Invoke-RuleFailure $File $Entry "'Match' has no key with a pattern"
        }
        [pscustomobject]$result
    }

    function Get-EntryLabel($Entry, [int] $Index) {
        $id = Get-Field $Entry 'Id'
        if ($id -is [string] -and -not [string]::IsNullOrWhiteSpace($id)) { $id } else { "#$Index" }
    }

    # Ids are unique across all three files, ignoring case (a hashtable's keys ignore case).
    $idFiles = @{}
    function Register-Id([string] $Id, [string] $File) {
        if ($idFiles.ContainsKey($Id)) {
            Invoke-RuleFailure $File $Id "Id is also used in '$($idFiles[$Id])'"
        }
        $idFiles[$Id] = $File
    }

    # Reads and parses one file to its top-level object; every file problem is thrown here.
    function Read-RuleFile([string] $Name) {
        $path = Join-Path -Path $dataFolder -ChildPath $Name
        try {
            $text = Get-BkFileText -Path $path
        } catch {
            Invoke-RuleFailure $Name '' "could not be read: $($_.Exception.Message)"
        }
        if ($null -eq $text) {
            Invoke-RuleFailure $Name '' 'file not found'
        }
        if ($text.Contains([string][char]0xFFFD)) {
            Invoke-RuleFailure $Name '' 'holds characters that could not be read; save it as UTF-8'
        }
        if ([string]::IsNullOrWhiteSpace($text)) {
            Invoke-RuleFailure $Name '' 'is empty'
        }
        try {
            $root = ConvertFrom-Json -InputObject $text -ErrorAction Stop
        } catch {
            Invoke-RuleFailure $Name '' "is not valid JSON: $($_.Exception.Message)"
        }
        if ($root -isnot [System.Management.Automation.PSCustomObject]) {
            Invoke-RuleFailure $Name '' 'must hold one JSON object at the top'
        }
        $root
    }

    function Get-EntryList($Root, [string] $Property, [string] $File) {
        if (-not $Root.PSObject.Properties[$Property]) {
            Invoke-RuleFailure $File '' "missing the '$Property' list"
        }
        , @(Get-Field $Root $Property | Where-Object { $null -ne $_ })
    }

    # --- known-bloat.json -----------------------------------------------------------------------------------------

    $file = 'known-bloat.json'
    $root = Read-RuleFile $file
    if (-not $root.PSObject.Properties['HelperNamePatterns']) {
        Invoke-RuleFailure $file '' "missing the 'HelperNamePatterns' list"
    }
    $helperPatterns = Get-TextList (Get-Field $root 'HelperNamePatterns') 'HelperNamePatterns' $file ''
    foreach ($pattern in $helperPatterns) { Assert-Wildcard $pattern $file '' }

    $knownBloat = @()
    $index = 0
    foreach ($entry in (Get-EntryList $root 'Entries' $file)) {
        $index++
        $label = Get-EntryLabel $entry $index
        $id = Get-RequiredText $entry 'Id' $file $label
        $category = Get-Field $entry 'Category'
        if ($category -cnotin @('Bloat', 'Pup')) {
            Invoke-RuleFailure $file $label "'Category' must be Bloat or Pup, not '$category'"
        }
        $safe = Get-Field $entry 'SafeToDisable'
        if ($safe -isnot [bool]) {
            Invoke-RuleFailure $file $label "'SafeToDisable' must be true or false, not '$safe'"
        }
        $knownBloat += [pscustomobject]@{
            PSTypeName    = 'BloatKiller.KnownBloatRule'
            Id            = $id
            Category      = $category
            Match         = Get-MatchObject (Get-Field $entry 'Match') $matchKeys $file $label
            Description   = Get-RequiredText $entry 'Description' $file $label
            SafeToDisable = $safe
            Action        = Get-RequiredText $entry 'Action' $file $label
            Notes         = ConvertTo-BkTextOrNull (Get-Field $entry 'Notes')
        }
    }
    foreach ($rule in $knownBloat) { Register-Id $rule.Id $file }

    # --- protected.json -------------------------------------------------------------------------------------------

    $file = 'protected.json'
    $root = Read-RuleFile $file
    $protected = @()
    $index = 0
    foreach ($entry in (Get-EntryList $root 'Entries' $file)) {
        $index++
        $label = Get-EntryLabel $entry $index
        $id = Get-RequiredText $entry 'Id' $file $label
        $match = Get-MatchObject (Get-Field $entry 'Match') $protectedMatchKeys $file $label

        $proof = Get-Field $entry 'Proof'
        if ($null -ne $proof -and $proof -isnot [System.Management.Automation.PSCustomObject]) {
            Invoke-RuleFailure $file $label "'Proof' must be an object with Signer and/or Folder"
        }
        $signer = @()
        $folder = @()
        if ($proof) {
            foreach ($name in $proof.PSObject.Properties.Name) {
                if (@('Signer', 'Folder') -cnotcontains $name) {
                    Invoke-RuleFailure $file $label "unknown proof key '$name' (allowed: Signer, Folder)"
                }
            }
            $signer = Get-TextList (Get-Field $proof 'Signer') 'Signer' $file $label
            $folder = Get-TextList (Get-Field $proof 'Folder') 'Folder' $file $label
        }
        if ($signer.Count -eq 0 -and $folder.Count -eq 0) {
            Invoke-RuleFailure $file $label 'a protected entry needs a signer or folder, so a copy elsewhere is not protected'
        }
        foreach ($pattern in $signer) { Assert-Wildcard $pattern $file $label }
        $folder = [string[]]@($folder | ForEach-Object { ConvertTo-BkExpandedPath $_ })
        foreach ($pattern in $folder) { Assert-Wildcard $pattern $file $label }

        $protected += [pscustomobject]@{
            PSTypeName  = 'BloatKiller.ProtectedRule'
            Id          = $id
            Description = Get-RequiredText $entry 'Description' $file $label
            Match       = $match
            Signer      = [string[]]$signer
            Folder      = $folder
        }
    }

    $coreProcesses = @()
    $index = 0
    foreach ($entry in (Get-EntryList $root 'CoreProcesses' $file)) {
        $index++
        $label = "CoreProcesses #$index"
        $name = Get-RequiredText $entry 'Name' $file $label
        if ($coreProcesses | Where-Object { $_.Name -eq $name }) {
            Invoke-RuleFailure $file $name "CoreProcesses lists '$name' twice"
        }
        $folders = Get-TextList (Get-Field $entry 'Folders') 'Folders' $file $name
        if ($folders.Count -eq 0) {
            Invoke-RuleFailure $file $name "missing or empty 'Folders'"
        }
        $coreProcesses += [pscustomobject]@{
            PSTypeName = 'BloatKiller.CoreProcess'
            Name       = $name
            Folders    = [string[]]@($folders | ForEach-Object { ConvertTo-BkExpandedPath $_ })
        }
    }
    foreach ($rule in $protected) { Register-Id $rule.Id $file }

    # --- lolbins.json ---------------------------------------------------------------------------------------------

    $file = 'lolbins.json'
    $root = Read-RuleFile $file
    $lolbins = @()
    $index = 0
    foreach ($entry in (Get-EntryList $root 'Entries' $file)) {
        $index++
        $label = Get-EntryLabel $entry $index
        $id = Get-RequiredText $entry 'Id' $file $label
        $binary = Get-TextList (Get-Field $entry 'Binary') 'Binary' $file $label
        if ($binary.Count -eq 0) {
            Invoke-RuleFailure $file $label "missing or empty 'Binary'"
        }
        $pattern = Get-RequiredText $entry 'ArgumentPattern' $file $label
        try {
            $regex = New-Object -TypeName System.Text.RegularExpressions.Regex -ArgumentList $pattern, 'IgnoreCase, CultureInvariant'
        } catch {
            $reason = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
            Invoke-RuleFailure $file $label "bad regular expression: $reason"
        }
        $lolbins += [pscustomobject]@{
            PSTypeName      = 'BloatKiller.LolbinRule'
            Id              = $id
            Binary          = $binary
            ArgumentPattern = $regex
            Reason          = Get-RequiredText $entry 'Reason' $file $label
        }
    }
    foreach ($rule in $lolbins) { Register-Id $rule.Id $file }

    [pscustomobject]@{
        PSTypeName         = 'BloatKiller.RuleSet'
        KnownBloat         = $knownBloat
        HelperNamePatterns = $helperPatterns
        Protected          = $protected
        CoreProcesses      = $coreProcesses
        Lolbins            = $lolbins
    }
}
