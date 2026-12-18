function Get-BkLolbinIndicator {
    <#
    .SYNOPSIS
        Flags a built-in Windows program (a LOLBin) run with arguments known to be abused.

    .DESCRIPTION
        Reads only the card and the context (Context.Rules.Lolbins); no system
        access. The command lines checked, each a program and its arguments:
        a process item's CommandLine (split with Split-BkCommandLine), a
        service or startup item's ExecutablePath and Arguments, each Exec action
        of a task, and the CommandLine of every running copy on the card. Each
        distinct pair is checked once.

        The program's file name is compared ignoring case; a name without an
        extension gets ".exe" (a Run key may say "powershell -enc ..."). This
        repeats the one-line rule in Resolve-BkExecutablePath, which searches
        the disk and so cannot be called here.

        Lolbin.KnownAbuse (Malicious, High): one indicator per card when any
        rule matches. Reason is the matched rules' Reasons (distinct, in rule
        order); Detail lists "<rule Id>: <program> <arguments>" for each match.

    .PARAMETER Card
        The BloatKiller.InfoCard.

    .PARAMETER Context
        The BloatKiller.IndicatorContext.

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        Get-BkLolbinIndicator -Card $card -Context $context
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    # Each command line as a program and its arguments.
    $commands = @()
    switch ($Card.Kind) {
        'Process' { $commands += Split-BkCommandLine $Card.Item.CommandLine }
        { $_ -in 'Service', 'StartupItem' } {
            $commands += [pscustomobject]@{ ExecutablePath = $Card.Item.ExecutablePath; Arguments = $Card.Item.Arguments }
        }
        'ScheduledTask' {
            $actions = @($Card.Item.Actions) | Where-Object { $null -ne $_ -and $_.Type -eq 'Exec' }    # (anchor C3)
            $commands += @($actions | ForEach-Object { [pscustomobject]@{ ExecutablePath = $_.ExecutablePath; Arguments = $_.Arguments } })
        }
    }
    foreach ($copy in @($Card.Processes)) {                                 # (anchor C4)
        $commands += Split-BkCommandLine $copy.Process.CommandLine
    }

    $seen = @{}
    $unique = @($commands | Where-Object { $_.ExecutablePath } | Where-Object {
            $key = ('{0}|{1}' -f $_.ExecutablePath, $_.Arguments).ToLowerInvariant()
            if ($seen.ContainsKey($key)) { $false } else { $seen[$key] = $true; $true }
        })

    $hits = @()
    foreach ($rule in @($Context.Rules.Lolbins)) {
        foreach ($command in $unique) {
            $leaf = ($command.ExecutablePath -split '[\\/]')[-1].ToLowerInvariant()
            if ($leaf -notmatch '\.') { $leaf += '.exe' }                   # (anchor C1)
            $arguments = $command.Arguments
            if ($rule.Binary -contains $leaf -and $rule.ArgumentPattern.IsMatch([string]$arguments)) {    # (anchor C2)
                $hits += [pscustomobject]@{ Rule = $rule; Text = ('{0}: {1} {2}' -f $rule.Id, $command.ExecutablePath, $arguments).TrimEnd() }
            }
        }
    }

    if ($hits.Count -gt 0) {
        $reasons = @($hits | ForEach-Object { $_.Rule.Reason } | Select-Object -Unique)
        ConvertTo-BkIndicator -Id 'Lolbin.KnownAbuse' -Category Malicious -Severity High `
            -Reason ($reasons -join ' ') `
            -Detail (($hits | ForEach-Object { $_.Text }) -join '; ')
    }
}
