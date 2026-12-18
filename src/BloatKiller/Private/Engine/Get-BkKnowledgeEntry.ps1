function Get-BkKnowledgeEntry {
    <#
    .SYNOPSIS
        Finds which rule-file entry (protected or known-bloat) a card's item is.

    .DESCRIPTION
        Reads only the card and the rule set. Order of decision:
          1. A core process (Kind Process only) running from its own folder.
          2. A protected entry whose name matches AND whose proof holds on the
             card's file (every listed proof kind: a valid signature by a listed
             signer; the file inside a listed folder). A name without proof is
             not protected and falls through.
          3. A known-bloat entry: any match key matches.
        Protected always beats known-bloat. Among several matches in a list the
        most specific key wins (service name, task path, file name, product,
        signer, company), then the earlier entry in the file; the others are
        listed in OtherMatches. Values are compared with -like (ignores case).

    .PARAMETER Card
        The BloatKiller.InfoCard.

    .PARAMETER Rules
        The BloatKiller.RuleSet (Get-BkRuleSet), for example $context.Rules.

    .OUTPUTS
        BloatKiller.KnowledgeEntry, or $null when nothing matches.

    .EXAMPLE
        Get-BkKnowledgeEntry -Card $card -Rules (Get-BkRuleSet)
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.KnowledgeEntry')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Rules
    )

    $keyRank = @('ServiceName', 'TaskPath', 'FileName', 'Product', 'Signer', 'Company')    # (anchor K1)
    $file = $Card.File

    # The card's values for one match key; $null values are left out.
    function Get-CardValue([string] $Key) {
        $values = switch ($Key) {
            'ServiceName' {
                if ($Card.Kind -eq 'Service') { $Card.Item.Name }
                $Card.StartMethods.Services | ForEach-Object { $_.Name }
                $Card.Processes | ForEach-Object { $_.HostedServices } | ForEach-Object { $_.Name }
            }
            'TaskPath' {
                if ($Card.Kind -eq 'ScheduledTask') { $Card.Item.FullName }
                $Card.StartMethods.ScheduledTasks | ForEach-Object { $_.FullName }
            }
            'FileName' { if ($file) { $file.FileName } }
            'Product' { if ($file) { $file.Product } }
            'Signer' { if ($file) { $file.Signer } }
            'Company' { if ($file) { $file.Company } }
        }
        @($values | Where-Object { $null -ne $_ })
    }

    $cardValues = @{}
    foreach ($key in $keyRank) { $cardValues[$key] = Get-CardValue $key }

    # One result per rule that matches: its best key, the card value, its place in the file.
    function Find-Match($RuleList) {
        $order = 0
        foreach ($rule in $RuleList) {
            $order++
            $rank = 0
            foreach ($key in $keyRank) {
                $patterns = @($rule.Match.$key)
                $value = $cardValues[$key] | Where-Object { $v = $_; @($patterns | Where-Object { $v -like $_ }).Count -gt 0 } | Select-Object -First 1
                if ($null -ne $value) {
                    [pscustomobject]@{ Rule = $rule; Rank = $rank; Order = $order; Key = $key; Value = $value }
                    break
                }
                $rank++
            }
        }
    }

    function New-Entry([string] $List, $found) {
        $ranked = @($found | Sort-Object -Property Rank, Order)                 # (anchor K6)
        $best = $ranked[0]
        $known = $List -eq 'KnownBloat'
        [pscustomobject]@{
            PSTypeName    = 'BloatKiller.KnowledgeEntry'
            List          = $List
            Id            = $best.Rule.Id
            Category      = if ($known) { $best.Rule.Category } else { $null }
            Description   = $best.Rule.Description
            SafeToDisable = if ($known) { $best.Rule.SafeToDisable } else { $false }
            Action        = if ($known) { $best.Rule.Action } else { $null }
            Notes         = if ($known) { $best.Rule.Notes } else { $null }
            MatchedKey    = $best.Key
            MatchedValue  = $best.Value
            OtherMatches  = [string[]]@($ranked | Select-Object -Skip 1 | ForEach-Object { $_.Rule.Id })
        }
    }

    if ($Card.Kind -eq 'Process') {                                         # (anchor K2)
        $path = ConvertTo-BkWindowsPath -Path $Card.Item.Path
        foreach ($core in $Rules.CoreProcesses) {
            foreach ($folder in $core.Folders) {
                if ($path -and $path -eq ($folder.TrimEnd('\') + '\' + $core.Name)) {
                    return [pscustomobject]@{
                        PSTypeName    = 'BloatKiller.KnowledgeEntry'
                        List          = 'Protected'
                        Id            = $core.Name
                        Category      = $null
                        Description   = 'A core Windows process.'
                        SafeToDisable = $false
                        Action        = $null
                        Notes         = $null
                        MatchedKey    = 'CoreProcess'
                        MatchedValue  = $path
                        OtherMatches  = [string[]]@()
                    }
                }
            }
        }
    }

    $protectedMatches = @(Find-Match $Rules.Protected | Where-Object {
            if ($null -eq $file) { return $false }    # no file, no proof (strict mode refuses its properties)
            $rule = $_.Rule
            $signerOk = $rule.Signer.Count -eq 0 -or ($file.SignatureStatus -eq 'Valid' -and @($rule.Signer | Where-Object { $file.Signer -like $_ }).Count -gt 0)    # (anchor K3)
            $folderOk = $rule.Folder.Count -eq 0 -or @($rule.Folder | Where-Object { $file.Path -like ($_.TrimEnd('\') + '\*') }).Count -gt 0                      # (anchor K4)
            $proven = $null -ne $file -and $signerOk -and $folderOk                # (anchor K5)
            $proven
        })
    if ($protectedMatches.Count -gt 0) { return (New-Entry 'Protected' $protectedMatches) }    # (anchor K7)

    $bloatMatches = @(Find-Match $Rules.KnownBloat)
    if ($bloatMatches.Count -gt 0) { New-Entry 'KnownBloat' $bloatMatches }
}
