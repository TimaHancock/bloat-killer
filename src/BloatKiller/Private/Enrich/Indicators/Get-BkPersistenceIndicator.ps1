function Get-BkPersistenceIndicator {
    <#
    .SYNOPSIS
        Indicators for unusual start spots and for a program set up to start in many places.

    .DESCRIPTION
        Reads the card's start methods only: no disk, no registry. Returns
        none or more BloatKiller.Indicator, at most one per Id:
          Persistence.Ifeo             an Image File Execution Options "debugger" (Medium)
          Persistence.WinlogonShell    a Winlogon Shell that isn't Windows' explorer.exe (High)
          Persistence.WinlogonUserinit a Winlogon Userinit that isn't Windows' userinit.exe (High)
          Persistence.AppInit          a DLL in AppInit_DLLs, enabled or not (Medium)
          Persistence.ManyPlaces       3 or more enabled start entries (Low)
        An enabled entry is a startup entry whose IsEnabled isn't $false, a
        task that is enabled, or a service that isn't Disabled. Running copies
        are not places.

    .PARAMETER Card
        A BloatKiller.InfoCard.

    .PARAMETER Context
        A BloatKiller.IndicatorContext. Not read here; every family takes it
        so Get-BkIndicators calls them alike.

    .OUTPUTS
        BloatKiller.Indicator

    .EXAMPLE
        Get-BkPersistenceIndicator -Card $card -Context $context
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike.')]
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    if ($null -eq $Card.StartMethods) {
        return
    }
    $startups = @($Card.StartMethods.StartupItems | Where-Object { $null -ne $_ })
    $services = @($Card.StartMethods.Services | Where-Object { $null -ne $_ })
    $tasks = @($Card.StartMethods.ScheduledTasks | Where-Object { $null -ne $_ })

    $ifeo = @($startups | Where-Object { $_.Location -eq 'IFEO' })
    if ($ifeo.Count -gt 0) {
        $detail = ($ifeo | ForEach-Object { "$($_.Name): $(if ($_.Command) { $_.Command } else { $_.ExecutablePath })" }) -join '; '
        ConvertTo-BkIndicator -Id 'Persistence.Ifeo' -Category Malicious -Severity Medium -Detail $detail `
            -Reason "Set as the 'debugger' of another program, so it runs whenever that program starts."
    }

    $expectedWinlogon = @{                                                  # (anchor I1)
        Shell    = @{ Leaf = 'explorer.exe'; Folders = @($env:SystemRoot) }
        Userinit = @{ Leaf = 'userinit.exe'; Folders = @("$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64") }
    }
    $wrong = @{ Shell = @(); Userinit = @() }
    foreach ($name in $expectedWinlogon.Keys) {
        $expected = $expectedWinlogon[$name]
        foreach ($entry in @($startups | Where-Object { $_.Location -eq 'Winlogon' -and $_.Name -eq $name })) {
            $program = ConvertTo-BkWindowsPath $(if ($entry.ExecutablePath) { $entry.ExecutablePath } else { $entry.Command })
            if (-not $program) {
                continue
            }
            $leaf = (($program -replace ',+$', '') -split '\\')[-1]                 # (anchor I2)
            $folder = if ($program.Contains('\')) { $program.Substring(0, $program.LastIndexOf('\')) }
            $fine = $leaf -eq $expected.Leaf -and ($null -eq $folder -or $expected.Folders -contains $folder)      # (anchor I3)
            if (-not $fine) {
                $wrong[$name] += @($program)
            }
        }
    }
    if ($wrong.Shell.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Persistence.WinlogonShell' -Category Malicious -Severity High -Detail ($wrong.Shell -join '; ') `
            -Reason 'Replaces or adds to the Windows desktop shell (Winlogon Shell).'
    }
    if ($wrong.Userinit.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Persistence.WinlogonUserinit' -Category Malicious -Severity High -Detail ($wrong.Userinit -join '; ') `
            -Reason "Runs at every sign-in through Winlogon's Userinit setting."
    }

    $appInit = @($startups | Where-Object { $_.Location -eq 'AppInit' })   # (anchor I4)
    if ($appInit.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Persistence.AppInit' -Category Malicious -Severity Medium -Detail (($appInit | ForEach-Object { $_.ExecutablePath }) -join '; ') `
            -Reason 'Listed in AppInit_DLLs, which loads a DLL into most programs. Windows blocks these when Secure Boot is on, so it may not load, but the setting itself is the sign.'
    }

    $manyPlaces = 3                                                         # (anchor I5)
    $enabled = @(
        @($services | Where-Object { $_.StartType -ne 'Disabled' } | ForEach-Object { "service $($_.Name)" })
        @($startups | Where-Object { $_.IsEnabled -ne $false } | ForEach-Object { "startup entry $($_.Name)" })
        @($tasks | Where-Object { $_.IsEnabled } | ForEach-Object { "task $($_.FullName)" })
    )
    if ($enabled.Count -ge $manyPlaces) {                                   # (anchor I6)
        ConvertTo-BkIndicator -Id 'Persistence.ManyPlaces' -Category Malicious -Severity Low -Detail ($enabled -join '; ') `
            -Reason "Set up to start in $($enabled.Count) places."
    }
}
